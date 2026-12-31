@moduledoc """
tokens: what work with a model costs, read from the transcripts of Claude Code, and the waste named by rule, without a model.

The price is counted in units of one fresh input token: read from cache 0.1,
written to a cache of 5 minutes 1.25, to one of 1 hour 2, out 5 (settings
`SHINCHOKU_TOKENS_...`). DuckDB streams the files and gives facts: the calls,
each message once, and the asks with the size and the hash of their answers.
The rules stand here, over those facts. Nothing of a transcript leaves DuckDB
but the name of a tool and the first 60 characters of a command, with secrets
masked before the cut. Design: merlin references/token-cases.md.

    of_total(1, 4) #=> 25
"""

use("deeta", [:as_json])
use("hikisuu", [:outcome])
use("junjo", [:sort_desc_by])
use("kazu", %i[ceil_div max min percent round_to sum])
use("kueri", %i[quote_str script_rows])
use("moji", %i[pad_left pad_right squish take_chars])
use("retsu", %i[first flat_map is_empty reject size])
use("settei", %i[merge resolve])
use("shuugou", [:unique])

@doc """
CASES: each waste by its name, with the one remedy.
"""
CASES = {
  wait: "wait in pieces under 5 min, up to 55; longer: hand over and end",
  large: "filter at the source; the whole into a file",
  read: "go on with what is there",
  command: "keep the answer, or ask only what changed",
  row: "one call, or all in one turn",
  context: "hand over on one page and begin fresh",
  load: "go on with what is there"
}

NAMES = {
  wait: "long wait with a large context",
  large: "large answer",
  read: "same read again",
  command: "same command, same answer",
  row: "small calls in a row",
  context: "context over the limit",
  load: "instruction loaded again"
}

@doc """
KINDS: what was asked again, from its word in the facts.
"""
KINDS = {"load" => :load, "read" => :read, "command" => :command}

@doc """
SECRETS: what is hidden in a shown command: a pattern and what stands for it, in this order.
"""
SECRETS = [
  %w[-----BEGIN.* ***],
  ["://[^/@ ]+@", "://***@"],
  [
    "(?i)((bearer|basic|token|--?[a-z0-9_-]*(secret|token|pass|pwd|key|auth|credential)[a-z0-9_-]*|-u)[ ]+)[^ ]+",
    "\\1***"
  ],
  [
    "(?i)([a-z0-9_-]*(secret|token|pass|pwd|key|auth|credential)[a-z0-9_-]*[\"']?[ ]*[=:][ ]*)(\"[^\"]*\"?|'[^']*'?|[^ ]+)",
    "\\1***"
  ],
  [
    "(gh[pousr]_|github_pat_|sk-|xox[a-z]-|AKIA|ASIA|glpat-|eyJ|AIza)[A-Za-z0-9_.-]{6,}",
    "***"
  ],
  ["[A-Za-z0-9+=]{20,}", "***"]
]

@doc """
defaults: every rule's limit and every price, each a setting `SHINCHOKU_TOKENS_NAME`.
"""
def defaults()
  {
    "tokens_dir" => path_join(getenv("HOME", "/"), ".claude/projects"),
    "tokens_price_read" => 0.1,
    "tokens_price_5m" => 1.25,
    "tokens_price_1h" => 2.0,
    "tokens_price_out" => 5.0,
    "tokens_chars_each" => 4,
    "tokens_image" => 1500,
    "tokens_wait_s" => 300,
    "tokens_wait_context" => 40000,
    "tokens_piece_s" => 270,
    "tokens_pieces_until_s" => 3300,
    "tokens_large" => 10000,
    "tokens_short" => 500,
    "tokens_again" => 200,
    "tokens_row" => 3,
    "tokens_row_answer" => 1000,
    "tokens_context" => 300_000,
    "tokens_threads" => 4,
    "tokens_read_tools" => "Read|Grep|Glob|WebFetch|WebSearch|mcp__.*__.*(get|list|search|read|find|query|status|show).*",
    "tokens_read_programs" => "[A-Za-z_][A-Za-z0-9_]*=[^ ]*|command -v|cd|ls|cat|bat|head|tail|wc|grep|rg|stat|file|du|df|pwd|echo|printf|date|which|sort|uniq|cut|tr|jq|ps|pgrep|uptime|sed -n|git( -C [^ ]+)? (log|show|diff|status|rev-parse|ls-files|ls-tree|grep|blame)|gh (pr|run|issue|release) (view|list|checks|diff)|kubectl( -[^ ]+ [^ ]+)* (get|describe|logs)"
  }
end

@doc """
masked_sql: the SQL that hides the secrets of a text and then cuts it to 60 characters.
"""
def masked_sql(field)
  hidden = reduce(
    fn(acc, p)
      "regexp_replace(#{acc}, #{quote_str(first(p))}, #{quote_str(p[1])}, 'g')"
    end,
    "regexp_replace(#{field}, '[[:space:]]+', ' ', 'g')",
    SECRETS
  )
  "left(#{hidden}, 60)"
end

@doc """
reads_only_sql: the SQL that says whether a call only reads: a tool named as reading, or a shell line whose every part begins with a reading program, writes to no file and holds no command of its own.
"""
def reads_only_sql(s)
  programs = s["tokens_read_programs"]
  part = "[[:space:]]*((command )?(#{programs})([[:space:]][^|;&]*)?)?"
  bare = "regexp_replace(regexp_replace(replace(command, chr(10), ';'), '\"[^\"]*\"|''[^'']*''', 'Q', 'g'), '[0-9&]*>+[[:space:]]*(/dev/null|&[0-9])', '', 'g')"
  join(
    [
      "case when command is null then regexp_full_match(tool, #{quote_str(s["tokens_read_tools"])})",
      "else regexp_full_match(#{bare}, #{quote_str("#{part}([|;&]+#{part})*")})",
      "and not regexp_matches(command, '[$][(]|`|<<') and not regexp_matches(#{bare}, '>') end"
    ],
    " "
  )
end

def words_sql(text)
  "list_distinct(regexp_extract_all(#{text}, '[A-Za-z0-9_.-]{4,}'))"
end

@doc """
statements: the SQL that turns the files into facts: every line once, broken ones as empty rows, the calls with each message counted in one file only, and the asks with their answers.
"""
def statements(s, files, since)
  listed = join(map(quote_str, files), ", ")
  [
    "SET threads = #{s["tokens_threads"]}",
    "CREATE TEMP TABLE parts AS SELECT * EXCLUDE (j), j, j->>'$.type' AS p FROM (SELECT n, f, type, subtype, t, id, u, unnest(CASE WHEN type = 'attachment' THEN [json_object('type', 'attachment', 'text', rendered::VARCHAR)] WHEN json_type(content) = 'ARRAY' AND json_array_length(content) > 0 THEN content::JSON[] ELSE [json_object('type', 'plain', 'text', content)] END) AS j FROM (SELECT row_number() OVER () AS n, filename AS f, type, subtype, epoch_ms(try_cast(\"timestamp\" AS TIMESTAMP)) AS t, attachment.type AS kind, rendered, message.id AS id, message.usage AS u, message.content AS content FROM read_json([#{listed}], filename = true, format = 'newline_delimited', ignore_errors = true, maximum_object_size = 268435456, columns = {type: 'VARCHAR', subtype: 'VARCHAR', \"timestamp\": 'VARCHAR', attachment: 'STRUCT(type VARCHAR)', rendered: 'JSON', message: 'STRUCT(id VARCHAR, usage JSON, content JSON)'})) WHERE type IS NULL OR type IN ('user', 'assistant') OR subtype = 'compact_boundary' OR kind = 'instructions')",
    "CREATE TEMP TABLE used AS SELECT f, id, min(n) AS n, min(t) AS t, max(coalesce((u->>'$.input_tokens')::BIGINT, 0)) AS fresh, max(coalesce((u->>'$.cache_creation_input_tokens')::BIGINT, 0)) AS new, max(coalesce((u->>'$.cache_creation.ephemeral_1h_input_tokens')::BIGINT, 0)) AS w1, max(coalesce((u->>'$.cache_read_input_tokens')::BIGINT, 0)) AS again, max(coalesce((u->>'$.output_tokens')::BIGINT, 0)) AS out FROM parts WHERE type = 'assistant' AND id IS NOT NULL AND u IS NOT NULL GROUP BY f, id",
    "CREATE TEMP TABLE calls AS SELECT *, new - w1 AS w5, fresh + new + again AS ctx, row_number() OVER w AS k, t - lag(t) OVER w AS gap, row_number() OVER (PARTITION BY id ORDER BY f LIKE '%/subagents/%', f) = 1 AS mine FROM (SELECT m.*, (SELECT count(*) FROM parts b WHERE b.f = m.f AND b.subtype = 'compact_boundary' AND b.n < m.n) AS epoch FROM used m WHERE fresh + new + again + out > 0) WINDOW w AS (PARTITION BY f ORDER BY n)",
    "CREATE TEMP TABLE asks AS SELECT a.f, a.id, a.n, r.t, a.tool, a.command, a.input, r.text, coalesce(length(r.text), 0) / #{s["tokens_chars_each"]} + r.images * #{s["tokens_image"]} AS tok FROM (SELECT f, n, id, j->>'$.id' AS use, j->>'$.name' AS tool, j->>'$.input.command' AS command, (j->'$.input')::VARCHAR AS input FROM parts WHERE p = 'tool_use') a JOIN (SELECT f, t, j->>'$.tool_use_id' AS use, CASE WHEN json_type(j, '$.content') = 'ARRAY' THEN array_to_string(json_extract_string(j, '$.content[*].text'), '') ELSE j->>'$.content' END AS text, CASE WHEN json_type(j, '$.content') = 'ARRAY' THEN len(list_filter(json_extract_string(j, '$.content[*].type'), lambda x: x = 'image')) ELSE 0 END AS images FROM parts WHERE p = 'tool_result') r USING (f, use)",
    "CREATE TEMP TABLE facts AS SELECT f, n, t, id, CASE WHEN regexp_matches(coalesce(command, input), '(SKILL|CLAUDE|AGENTS)[.]md') THEN 'load' WHEN tool = 'Read' THEN 'read' ELSE 'command' END AS kind, tool, coalesce(command, input->>'$.file_path', '') AS shown, md5(tool || coalesce(command, input)) AS ask, md5(text) AS answer, tok, count(*) OVER (PARTITION BY f, id) AS mates, #{reads_only_sql(s)} AS reads FROM asks UNION ALL SELECT f, n, t, NULL, 'load', CASE WHEN type = 'attachment' THEN 'instructions' ELSE 'Skill' END, CASE WHEN type = 'attachment' THEN '' ELSE regexp_extract(j->>'$.text', '^Base directory for this skill: ([^' || chr(10) || ']*)', 1) END, CASE WHEN type = 'attachment' THEN md5(j->>'$.text') ELSE split_part(j->>'$.text', chr(10), 1) END, '', length(j->>'$.text') / #{s["tokens_chars_each"]}, 1, false FROM parts WHERE type = 'attachment' OR (type = 'user' AND starts_with(j->>'$.text', 'Base directory for this skill: '))",
    "CREATE TEMP TABLE placed AS SELECT x.*, c.k, c.ctx, c.epoch, c.mine, e.last - c.k - 1 AS later, e.last > c.k AS paid, coalesce(nx.w1 > nx.w5, false) AS hour, row_number() OVER (PARTITION BY x.f, c.epoch, x.ask, x.answer ORDER BY x.n) - 1 AS seen FROM facts x ASOF JOIN calls c ON x.f = c.f AND x.n >= c.n JOIN (SELECT f, epoch, max(k) AS last FROM calls GROUP BY f, epoch) e ON e.f = c.f AND e.epoch = c.epoch LEFT JOIN calls nx ON nx.f = c.f AND nx.k = c.k + 1",
    "CREATE TEMP TABLE solo AS SELECT p.f, p.k, #{words_sql("coalesce(a.command, a.input)")} AS asked, #{words_sql("a.text")} AS told FROM placed p JOIN asks a ON a.f = p.f AND a.n = p.n WHERE p.reads AND p.mates = 1 AND p.tok <= #{s["tokens_row_answer"]} AND p.t >= #{since}",
    "CREATE TEMP TABLE leaning AS SELECT a.f, a.k, max(b.k) AS on_k FROM solo a JOIN solo b ON a.f = b.f AND b.k < a.k AND b.k >= a.k - 20 WHERE list_has_any(list_filter(a.asked, lambda x: NOT list_contains(b.asked, x)), b.told) GROUP BY a.f, a.k"
  ]
end

@doc """
query: the facts of the window as one document: the broken lines and, for each file with a call in it, its calls and its asks.
"""
def query(s, since)
  "SELECT to_json({broken: (SELECT count(*) FROM parts WHERE type IS NULL), lanes: (SELECT coalesce(list(l), []) FROM (SELECT c.f, (SELECT max(ctx) FROM calls b WHERE b.f = c.f AND b.k = 1) AS start, list({k: k, stamp: strftime(make_timestamp(t * 1000), '%m-%d %H:%M'), gap: coalesce(gap, 0), fresh: fresh, w5: w5, w1: w1, again: again, out: out, ctx: ctx} ORDER BY k) AS calls, (SELECT coalesce(list({k: p.k, stamp: strftime(make_timestamp(p.t * 1000), '%m-%d %H:%M'), kind: kind, tool: tool, shown: #{masked_sql("replace(left(shown, 400), #{quote_str(getenv("HOME", "/"))}, '~')")}, tok: tok::BIGINT, ctx: ctx, later: later, paid: paid, hour: hour, seen: seen, mates: mates, solo: solo.k IS NOT NULL, leans: coalesce(on_k, 0)} ORDER BY p.n), []) FROM placed p LEFT JOIN solo ON solo.f = p.f AND solo.k = p.k LEFT JOIN leaning ON leaning.f = p.f AND leaning.k = p.k WHERE p.f = c.f AND p.mine AND p.t >= #{since} AND (tok >= #{s["tokens_again"]} OR solo.k IS NOT NULL)) AS asks FROM calls c WHERE mine AND t >= #{since} GROUP BY c.f ORDER BY c.f) l)})::VARCHAR AS doc"
end

@doc """
of_total: a part of a whole in whole percent, 0 of nothing.

    of_total(1, 0) #=> 0
"""
def of_total(part, whole)
  if whole == 0
    0
  else
    round_to(percent(part, whole), 0)
  end
end

@doc """
wrote: the price of what a call wrote anew: its two lives of the cache and the fresh input.

    wrote(defaults, {"fresh" => 2, "w5" => 4, "w1" => 1}) #=> 9
"""
def wrote(s, c)
  c["fresh"] + c["w5"] * s["tokens_price_5m"] + c["w1"] * s["tokens_price_1h"]
end

@doc """
spent: the price of one call by its parts: read again, written anew, out, and all of it.
"""
def spent(s, c)
  again = c["again"] * s["tokens_price_read"]
  anew = wrote(s, c)
  out = c["out"] * s["tokens_price_out"]
  {again:, anew:, out:, units: again + anew + out}
end

@doc """
begun: the price of a fresh start in a lane: its first context, written once.
"""
def begun(s, lane)
  lane["start"] * s["tokens_price_5m"]
end

@doc """
waited: the calls of a lane that came after a wait over the limit.
"""
def waited(s, lane)
  filter((c) -> c["gap"] >= s["tokens_wait_s"] * 1000, lane["calls"])
end

@doc """
rewrites: the waits after which a large context was written again.
"""
def rewrites(s, lane)
  filter(
    fn(c)
      new = c["w5"] + c["w1"]
      new >= s["tokens_wait_context"] and new > c["again"]
    end,
    waited(s, lane)
  )
end

@doc """
found: one waste at its place; the remedy is never dearer than the waste.
"""
def found(kind, lane, x, units, remedy, shown)
  {
    kind:,
    lane: lane["name"],
    stamp: x["stamp"],
    count: 1,
    units:,
    remedy: min(units, remedy),
    shown:
  }
end

@doc """
waits: each long wait with a large context; the remedy is waiting in pieces, or past their end a fresh start.
"""
def waits(s, lane)
  map(
    fn(c)
      remedy = if c["gap"] <= s["tokens_pieces_until_s"] * 1000
        ceil_div(c["gap"], s["tokens_piece_s"] * 1000) *
          c["ctx"] *
          s["tokens_price_read"]
      else
        begun(s, lane)
      end
      found(
        :wait,
        lane,
        c,
        wrote(s, c),
        remedy,
        "#{round_to(c["gap"] / 60000, 0)} min"
      )
    end,
    rewrites(s, lane)
  )
end

@doc """
carried: the price of an answer: written once, then read again at every later call; nothing when no call followed.
"""
def carried(s, a)
  if a["paid"]
    rate = if a["hour"]
      s["tokens_price_1h"]
    else
      s["tokens_price_5m"]
    end
    a["tok"] * (rate + a["later"] * s["tokens_price_read"])
  else
    0
  end
end

def shown_ask(a)
  squish("#{a["tool"]} #{a["shown"]}")
end

@doc """
large_answers: each answer over the limit, the first time it is given; the remedy is a short one.
"""
def large_answers(s, lane)
  map(
    fn(a)
      units = carried(s, a)
      found(
        :large,
        lane,
        a,
        units,
        units * s["tokens_short"] / a["tok"],
        "#{short_count(a["tok"])} read again #{a["later"]} times: #{shown_ask(a)}"
      )
    end,
    filter(
      (a) -> a["tok"] >= s["tokens_large"] and a["seen"] == 0 and a["paid"],
      lane["asks"]
    )
  )
end

@doc """
repeats: each ask given the same answer again in one context, by what was asked: a read, a command, an instruction. It costs the answer and its share of the call.
"""
def repeats(s, lane)
  map(
    fn(a)
      call = a["ctx"] * s["tokens_price_read"] / a["mates"]
      found(
        get(KINDS, a["kind"]),
        lane,
        a,
        carried(s, a) + call,
        0,
        shown_ask(a)
      )
    end,
    filter((a) -> a["seen"] > 0 and a["tok"] >= s["tokens_again"], lane["asks"])
  )
end

@doc """
runs: the calls in a row with one small reading ask each, none leaning on an answer inside its run.

    map(size, runs([{"k" => 1, "leans" => 0}, {"k" => 2, "leans" => 0}, {"k" => 3, "leans" => 2}])) #=> [2, 1]
"""
def runs(solos)
  r = reduce(
    fn(acc, a)
      if acc[:last] != nil and
          a["k"] == acc[:last] + 1 and
          a["leans"] < acc[:from]
        merge(acc, {last: a["k"], run: retsu::push(acc[:run], a)})
      else
        {
          last: a["k"],
          from: a["k"],
          run: [a],
          done: retsu::push(acc[:done], acc[:run])
        }
      end
    end,
    {last: nil, from: 0, run: [], done: []},
    solos
  )
  reject(is_empty, retsu::push(r[:done], r[:run]))
end

@doc """
rows_of_calls: each run at least as long as the limit; the remedy is one call.
"""
def rows_of_calls(s, lane)
  long = filter(
    (r) -> size(r) >= s["tokens_row"],
    runs(filter((a) -> a["solo"], lane["asks"]))
  )
  map(
    fn(r)
      each = map((a) -> a["ctx"] * s["tokens_price_read"], r)
      found(
        :row,
        lane,
        first(r),
        sum(each),
        first(each),
        "#{size(r)} calls from #{shown_ask(first(r))}"
      )
    end,
    long
  )
end

@doc """
over_limit: the calls of a lane with a context over the limit, as one waste; the remedy is the same work after a hand-over, begun fresh again each time the limit comes back.
"""
def over_limit(s, lane)
  limit = s["tokens_context"]
  start = lane["start"]
  r = reduce(
    fn(acc, c)
      if c["ctx"] <= limit
        merge(acc, {size: nil, before: c["ctx"]})
      else
        grown = if acc[:size].nil?
          limit
        else
          acc[:size] + max(c["ctx"] - acc[:before], 0)
        end
        fresh = grown >= limit and start < limit
        now = if fresh
          start
        else
          min(grown, c["ctx"])
        end
        {
          size: now,
          before: c["ctx"],
          count: acc[:count] + 1,
          units: acc[:units] + c["again"] * s["tokens_price_read"],
          remedy: acc[:remedy] +
            now * s["tokens_price_read"] +
            if fresh
              begun(s, lane)
            else
              0
            end,
          first: acc[:first] or c,
          top: max(acc[:top], c["ctx"])
        }
      end
    end,
    {size: nil, before: 0, count: 0, units: 0, remedy: 0, first: nil, top: 0},
    lane["calls"]
  )
  if r[:count] == 0
    []
  else
    [
      assoc(
        found(
          :context,
          lane,
          r[:first],
          r[:units],
          r[:remedy],
          "up to #{short_count(r[:top])}"
        ),
        :count,
        r[:count]
      )
    ]
  end
end

@doc """
wastes: every waste of a lane, by all the rules.
"""
def wastes(s, lane)
  flat_map(
    [waits, large_answers, repeats, rows_of_calls, over_limit],
    (rule) -> rule(s, lane)
  )
end

@doc """
by_kind: wastes as one line for each kind, the dearest first, each with its dearest place.
"""
def by_kind(found_ones)
  sort_desc_by(
    (k) -> k[:units],
    map(
      fn(kind)
        mine = filter((w) -> w[:kind] == kind, found_ones)
        top = first(sort_desc_by((w) -> w[:units], mine))
        {
          kind:,
          count: sum(map((w) -> w[:count], mine)),
          units: sum(map((w) -> w[:units], mine)),
          remedy: sum(map((w) -> w[:remedy], mine)),
          top:
        }
      end,
      unique(map((w) -> w[:kind], found_ones))
    )
  )
end

@doc """
name_of: a session as the first 8 characters of its id, a helper as its session and its own.

    name_of("/p/x/75725560-cb02.jsonl") #=> "75725560"
    name_of("/p/x/75725560-cb02/subagents/agent-aa37ec4dcd7f35056.jsonl") #=> "75725560/aa37ec4dc"
"""
def name_of(path)
  own = path_basename(path)
  if contains?(path, "/subagents/")
    session = path_basename(first(split(path, "/subagents/")))
    "#{take_chars(session, 8)}/#{take_chars(replace(replace(own, "agent-", ""), ".jsonl", ""), 9)}"
  else
    take_chars(own, 8)
  end
end

@doc """
added: the sums of a list of calls: how many, their price by parts, and the plain tokens.
"""
def added(s, calls)
  costs = map((c) -> spent(s, c), calls)
  total = (key) -> sum(map((c) -> get(c, key), calls))
  priced = (key) -> sum(map((c) -> get(c, key), costs))
  {
    calls: size(calls),
    context: if is_empty(calls)
      0
    else
      round_to(total("ctx") / size(calls), 0)
    end,
    units: priced(:units),
    again: priced(:again),
    anew: priced(:anew),
    out: priced(:out),
    tokens: {
      fresh: total("fresh"),
      anew_5m: total("w5"),
      anew_1h: total("w1"),
      again: total("again"),
      out: total("out")
    }
  }
end

@doc """
weighed: a lane with its sums, its waits and its wastes.
"""
def weighed(s, lane)
  named = assoc(lane, "name", name_of(lane["f"]))
  long = waited(s, lane)
  merge(
    added(s, lane["calls"]),
    {
      name: named["name"],
      helper: contains?(lane["f"], "/subagents/"),
      waits: size(long),
      waited_s: round_to(sum(map((c) -> c["gap"], long)) / 1000, 0),
      waits_units: sum(map((c) -> wrote(s, c), rewrites(s, lane))),
      wastes: wastes(s, named)
    }
  )
end

@doc """
trend: for each day of the window its price and its dearest waste.

    trend(defaults, [], []) #=> []
"""
def trend(s, lanes, found_ones)
  day = (x) -> take_chars(x, 5)
  calls = flat_map(lanes, (l) -> l["calls"])
  map(
    fn(d)
      top = by_kind(filter((w) -> day(w[:stamp]) == d, found_ones))
      {
        day: d,
        units: sum(
          map(
            (c) -> spent(s, c)[:units],
            filter((c) -> day(c["stamp"]) == d, calls)
          )
        ),
        top: if not is_empty(top)
          first(top)[:kind]
        end
      }
    end,
    sort_keyed((d) -> d, unique(map((c) -> day(c["stamp"]), calls)))
  )
end

@doc """
report: the whole answer as one record, from the facts of the files.
"""
def report(s, facts, days)
  lanes = facts["lanes"]
  each = map((l) -> weighed(s, l), lanes)
  found_ones = flat_map(each, (l) -> l[:wastes])
  merge(
    added(s, flat_map(lanes, (l) -> l["calls"])),
    {
      days:,
      broken: facts["broken"],
      sessions: size(reject((l) -> l[:helper], each)),
      helpers: size(filter((l) -> l[:helper], each)),
      waits: sum(map((l) -> l[:waits], each)),
      waited_s: sum(map((l) -> l[:waited_s], each)),
      waits_units: sum(map((l) -> l[:waits_units], each)),
      cases: map(
        (k) -> merge(k, {name: get(NAMES, k[:kind]), do: get(CASES, k[:kind])}),
        by_kind(found_ones)
      ),
      trend: trend(s, lanes, found_ones),
      lanes: sort_desc_by((l) -> l[:units], each)
    }
  )
end

@doc """
short_count: a count as people say it.

    short_count(566000) #=> "566k"
    short_count(2400000) #=> "2.4M"
"""
def short_count(n)
  if n >= 1_000_000
    "#{round_to(n / 1_000_000, 1)}M"
  elsif n >= 1000
    "#{round_to(n / 1000, 0)}k"
  else
    "#{round_to(n, 0)}"
  end
end

def hours(seconds)
  "#{round_to(seconds / 3600, 1)} h"
end

@doc """
case_lines: one waste in two lines: what, how dear, what the remedy would have cost and the dearest place; then what to do.
"""
def case_lines(i, c)
  [
    "#{i}. #{c[:name]} ×#{c[:count]}: #{short_count(c[:units])}, with the remedy #{short_count(c[:remedy])}; #{c[:top][:lane]} #{c[:top][:stamp]}, #{c[:top][:shown]}",
    "   do: #{c[:do]}"
  ]
end

def shares(r)
  "read again #{of_total(r[:again], r[:units])}%, written anew #{of_total(r[:anew], r[:units])}%, out #{of_total(r[:out], r[:units])}%"
end

@doc """
head_lines: the sums of the window in two lines, a third for broken lines, and the days when there are several.
"""
def head_lines(r)
  days = if size(r[:trend]) > 1 and r[:days] > 1
    [
      "days: #{join(map((d) -> squish("#{d[:day]} #{short_count(d[:units])} #{if d[:top] != nil
  "(#{to_s(d[:top])})"
end}"), r[:trend]), ", ")}"
    ]
  end
  broken = if r[:broken] > 0
    ["⚠️ #{r[:broken]} broken lines left out"]
  end
  append(
    [
      "last #{r[:days] * 24} h: #{r[:sessions]} sessions, #{r[:helpers]} helpers, #{r[:calls]} calls of #{short_count(r[:context])} context, #{short_count(r[:units])} units",
      "#{shares(r)}; waits over 5 min #{r[:waits]} (#{hours(r[:waited_s])}), written anew after them #{short_count(r[:waits_units])}"
    ],
    broken or [],
    days or []
  )
end

def numbered(cases)
  flat_map(retsu::enumerate(cases), (p) -> case_lines(first(p) + 1, p[1]))
end

@doc """
short_text: the answer by default: the sums and the three dearest wastes.
"""
def short_text(r)
  if is_empty(r[:cases])
    join_lines(append(head_lines(r), ["🟢 no waste named"]))
  else
    join_lines(
      append(
        head_lines(r),
        ["🔴 dearest (they overlap):"],
        numbered(take(3, r[:cases]))
      )
    )
  end
end

def lane_line(l)
  cell = (v) -> pad_left("#{v}", 8, " ")
  t = l[:tokens]
  join(
    [
      pad_right(l[:name], 19, " "),
      cell(l[:calls]),
      cell(short_count(l[:context])),
      cell(short_count(l[:units])),
      cell("#{of_total(l[:again], l[:units])}%"),
      cell("#{of_total(l[:anew], l[:units])}%"),
      cell("#{of_total(l[:out], l[:units])}%"),
      cell(l[:waits]),
      cell(hours(l[:waited_s])),
      cell(short_count(l[:waits_units])),
      cell(short_count(t[:out])),
      cell(short_count(t[:fresh] + t[:anew_5m] + t[:anew_1h])),
      cell(short_count(t[:again]))
    ],
    ""
  )
end

@doc """
full_text: every waste by kind, then a line for each session and helper, the dearest first, with its three dearest wastes.
"""
def full_text(r)
  titles = %w[
    calls
    context
    units
    again
    anew
    out
    waits
    waited
    rewrote
    t.out
    t.anew
    t.again
  ]
  join_lines(
    append(
      head_lines(r),
      numbered(r[:cases]),
      ["", join(prepend_name(map((t) -> pad_left(t, 8, " "), titles)), "")],
      flat_map(
        r[:lanes],
        fn(l)
          append(
            [lane_line(l)],
            map(
              fn(k)
                "    #{get(NAMES, k[:kind])} ×#{k[:count]}: #{short_count(k[:units])}, with the remedy #{short_count(k[:remedy])}; #{k[:top][:stamp]}, #{k[:top][:shown]}"
              end,
              take(3, by_kind(l[:wastes]))
            )
          )
        end
      )
    )
  )
end

def prepend_name(cells)
  append([pad_right("session/helper", 19, " ")], cells)
end

@doc """
host: the world of this machine: its settings and its clock.
"""
def host()
  {settings: resolve("shinchoku", defaults, nil, (n) -> getenv(n)), now: now_ms}
end

@doc """
transcripts: the files under a directory that were written since a moment; `part` keeps those with it in their path.
"""
def transcripts(dir, since, part)
  sort_keyed(
    (f) -> f,
    filter(
      fn(f)
        ends_with?(f, ".jsonl") and
          contains?(f, part) and
          file_mtime_ms(f) >= since
      end,
      walk_dir(dir)
    )
  )
end

@doc """
measure: the report over the transcripts of the last days.
"""
def measure(world, days, part)
  s = world.settings
  dir = s["tokens_dir"]
  if not is_dir?(dir)
    raise(:not_found, "there is no directory #{dir}")
  end
  since = world.now - days * 86_400_000
  files = transcripts(dir, since, part)
  facts = if is_empty(files)
    {"broken" => 0, "lanes" => []}
  else
    json_read(
      as_json(
        first(script_rows(statements(s, files, since), query(s, since))),
        "doc"
      )
    )
  end
  report(s, facts, days)
end

LINE = {
  name: "shinchoku tokens",
  about: "what work with a model cost, and the three dearest wastes; in units of one fresh input token",
  flags: {
    days: {default: 1, about: "how many days back, each 24 hours", min: 1},
    session: {default: "", about: "only the paths with this text"},
    full: {default: false, about: "every session and helper"},
    json: {default: false, about: "the whole record as JSON"}
  }
}

@doc """
door: `shinchoku tokens` with its words, answered as {status, line} or {status, err}; transcripts that cannot be read are exit 2.
"""
def door(world, args)
  o = outcome(args, LINE)
  if o[:kind] == :usage
    {status: o[:status], err: o[:text]}
  elsif o[:kind] != :run
    {status: 0, line: o[:text]}
  else
    begin
      r = measure(world, o[:opts][:days], o[:opts][:session])
      line = if o[:opts][:json]
        json_stringify(r)
      elsif o[:opts][:full]
        full_text(r)
      else
        short_text(r)
      end
      {status: 0, line:}
    rescue e
      {
        status: 2,
        err: "shinchoku tokens: #{take_chars(squish(e.message), 300)}"
      }
    end
  end
end

test "short_count"
  assert short_count(566_000) == "566k"
end

test "name_of"
  assert name_of("/p/x/75725560-cb02.jsonl") == "75725560"
end

test "wrote"
  assert wrote(defaults, {"fresh" => 2, "w5" => 4, "w1" => 1}) == 9
end

test "of_total"
  assert of_total(1, 0) == 0
end

NOON = 1_770_120_000_000

@doc """
stamp_of: a second after noon of the planted day as a transcript writes it.

    stamp_of(61) #=> "2026-02-03T12:01:01.000Z"
"""
def stamp_of(s)
  two = (n) -> pad_left("#{n}", 2, "0")
  hour = 12 + kazu::floor_div(s, 3600)
  "2026-02-03T#{two(hour)}:#{two(kazu::floor_div(s % 3600, 60))}:#{two(s % 60)}.000Z"
end

def use_of(id, tool, input, answer)
  {id:, tool:, input:, answer:}
end

def bash(id, command, answer)
  use_of(id, "Bash", {"command" => command, "description" => "PRIVATE"}, answer)
end

@doc """
turn: the lines of one message: a line of thought and a line for each ask, all with the same id and usage, then the answers.
"""
def turn(id, at_s, usage, uses)
  written = usage[:w5] or 0
  hour = usage[:w1] or 0
  line = fn(content)
    json_stringify(
      {
        "type" => "assistant",
        "timestamp" => stamp_of(at_s),
        "message" => {
          "id" => id,
          "content" => [content],
          "usage" => {
            "input_tokens" => usage[:fresh] or 0,
            "cache_creation_input_tokens" => written + hour,
            "cache_read_input_tokens" => usage[:again] or 0,
            "output_tokens" => usage[:out] or 0,
            "cache_creation" => {
              "ephemeral_5m_input_tokens" => written,
              "ephemeral_1h_input_tokens" => hour
            }
          }
        }
      }
    )
  end
  append(
    [line({"type" => "text", "text" => "PRIVATE thought"})],
    map(
      fn(u)
        line(
          {
            "type" => "tool_use",
            "id" => u[:id],
            "name" => u[:tool],
            "input" => u[:input]
          }
        )
      end,
      uses
    ),
    map(
      fn(u)
        said_line(
          at_s,
          [
            {
              "type" => "tool_result",
              "tool_use_id" => u[:id],
              "content" => u[:answer]
            }
          ]
        )
      end,
      uses
    )
  )
end

def said_line(at_s, content)
  json_stringify(
    {
      "type" => "user",
      "timestamp" => stamp_of(at_s),
      "message" => {"role" => "user", "content" => content}
    }
  )
end

def skill_line(at_s, name)
  said_line(
    at_s,
    [
      {
        "type" => "text",
        "text" => unlines(
          [
            "Base directory for this skill: /s/#{name}",
            moji::repeated("PRIVATE ", 200)
          ]
        )
      }
    ]
  )
end

def compacted(at_s)
  json_stringify(
    {
      "type" => "system",
      "subtype" => "compact_boundary",
      "timestamp" => stamp_of(at_s)
    }
  )
end

@doc """
text_of_tokens: a text of so many tokens with a word of its own in it.
"""
def text_of_tokens(word, n)
  take_chars("#{word}#{moji::repeated(" .", n * 2)}", n * 4)
end

@doc """
steady: calls of one context, 10 seconds apart, that ask nothing.
"""
def steady(prefix, from_s, n, context)
  flat_map(
    range(0, n),
    (i) -> turn("#{prefix}#{i}", from_s + i * 10, {again: context}, [])
  )
end

@doc """
planted: a world whose transcripts are these files, each a path under its directory and its lines.
"""
def planted(files)
  dir = temp_dir("tokens")
  map(
    fn(f)
      path = path_join(dir, first(f))
      mkdir_p(path_dirname(path))
      write_file(path, unlines(f[1]))
    end,
    files
  )
  {settings: merge(defaults, {"tokens_dir" => dir}), now: NOON + 6 * 3_600_000}
end

def helper_file(id)
  "p/5e550000-x/subagents/agent-#{id}.jsonl"
end

def waiting_lines()
  append(
    turn("w1", 0, {w5: 50000}, []),
    turn("w2", 600, {w5: 60000}, []),
    turn("w3", 4600, {w5: 70000}, [])
  )
end

def large_lines()
  append(
    turn(
      "l1",
      0,
      {again: 20000},
      [bash("lu", "make all", text_of_tokens("big", 10000))]
    ),
    steady("l_", 10, 3, 30000)
  )
end

def read_lines_twice()
  flat_map(
    [1, 2],
    fn(i)
      turn(
        "r#{i}",
        i * 10,
        {again: 20000},
        [
          use_of(
            "ru#{i}",
            "Read",
            {"file_path" => "/a/tea.b"},
            text_of_tokens("tea", 400)
          )
        ]
      )
    end
  )
end

def command_lines()
  flat_map(
    [1, 2],
    fn(i)
      turn(
        "c#{i}",
        i * 10,
        {again: 20000},
        [bash("cu#{i}", "make tea", text_of_tokens("tea", 200))]
      )
    end
  )
end

def row_lines()
  flat_map(
    [1, 2, 3],
    fn(i)
      turn(
        "o#{i}",
        i * 10,
        {again: 20000},
        [bash("ou#{i}", "ls dir#{i}", "leaf#{i}")]
      )
    end
  )
end

def load_lines()
  append(
    turn("d1", 0, {again: 20000}, []),
    [skill_line(1, "naming")],
    turn("d2", 10, {again: 20000}, []),
    [skill_line(11, "naming")],
    turn("d3", 20, {again: 20000}, [])
  )
end

def over_lines()
  append(
    turn("x1", 0, {w5: 100_000}, []),
    turn("x2", 10, {again: 300_001}, []),
    turn("x3", 20, {again: 310_001}, [])
  )
end

@doc """
clean_lines: a session that stands at each limit and never over it: a wait of 299 seconds, a long one with a small context, an answer of 9999 tokens, a read again after the context was made small, one with another answer, two asks in a row and a third that leans on them, a full context.
"""
def clean_lines()
  append(
    turn("k1", 0, {w5: 50000}, []),
    turn("k2", 299, {w5: 60000}, []),
    turn("k3", 900, {w5: 39999}, []),
    turn(
      "k4",
      910,
      {again: 60000},
      [bash("ku4", "make all", text_of_tokens("big", 9999))]
    ),
    turn(
      "k5",
      920,
      {again: 60000},
      [
        use_of(
          "ku5",
          "Read",
          {"file_path" => "/a/tea.b"},
          text_of_tokens("tea", 400)
        )
      ]
    ),
    [compacted(925)],
    turn(
      "k6",
      930,
      {again: 60000},
      [
        use_of(
          "ku6",
          "Read",
          {"file_path" => "/a/tea.b"},
          text_of_tokens("tea", 400)
        )
      ]
    ),
    turn(
      "k7",
      940,
      {again: 60000},
      [
        use_of(
          "ku7",
          "Read",
          {"file_path" => "/a/tea.b"},
          text_of_tokens("milk", 1001)
        )
      ]
    ),
    turn("k8", 950, {again: 60000}, [bash("ku8", "ls garden", "teahouse")]),
    turn("k9", 960, {again: 60000}, [bash("ku9", "ls lake", "swan")]),
    turn(
      "k10",
      970,
      {again: 60000},
      [bash("ku10", "ls garden/teahouse", "door")]
    ),
    turn("k11", 980, {again: 300_000}, [])
  )
end

def told(world, args)
  json_read(door(world, append(["--json"], args))[:line])
end

def kinds_of(world)
  map(
    fn(c)
      [c["kind"], c["count"], round_to(c["units"], 0), round_to(c["remedy"], 0)]
    end,
    told(world, [])["cases"]
  )
end

test "the meter counts each message once and gives the known sums of a planted session", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  first_call = turn(
    "a1",
    0,
    {fresh: 10, w5: 1000, out: 100},
    [bash("u1", "make tea", "ok"), bash("u2", "make milk", "ok")]
  )
  r = told(
    planted(
      [
        [
          "p/5e550000-x.jsonl",
          append(
            first_call,
            ["{\"type\":\"assistant\",\"mess", "no json"],
            turn("a2", 400, {w1: 500, again: 1000, out: 20}, [])
          )
        ],
        [
          "p/5e560000-y.jsonl",
          append(first_call, turn("b1", 9, {again: 7}, []))
        ],
        [helper_file("abc"), turn("h1", 5, {again: 4000, out: 2}, [])]
      ]
    ),
    []
  )
  assert r["calls"] == 4
  assert r["sessions"] == 2
  assert r["helpers"] == 1
  assert r["broken"] == 2
  assert r["tokens"] ==
    {
      "fresh" => 10,
      "anew_5m" => 1000,
      "anew_1h" => 500,
      "again" => 5007,
      "out" => 122
    }
  assert round_to(r["again"], 1) == 500.7
  assert r["anew"] == 2260
  assert r["out"] == 610
  assert round_to(r["units"], 1) == 3370.7
  assert r["context"] == 1629
  assert r["waits"] == 1
  assert r["waited_s"] == 400
  assert r["waits_units"] == 0
end

test "each planted waste is named once and a clean session names none", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  assert kinds_of(planted([[helper_file("wait"), waiting_lines]])) ==
    [["wait", 2, 162_500, 80500]]
  assert kinds_of(planted([[helper_file("large"), large_lines]])) ==
    [["large", 1, 14500, 725]]
  assert kinds_of(planted([[helper_file("read"), read_lines_twice]])) ==
    [["read", 1, 2000, 0]]
  assert kinds_of(planted([[helper_file("command"), command_lines]])) ==
    [["command", 1, 2000, 0]]
  assert kinds_of(planted([[helper_file("row"), row_lines]])) ==
    [["row", 1, 6000, 2000]]
  assert kinds_of(planted([[helper_file("load"), load_lines]])) ==
    [["load", 1, 2513, 0]]
  assert kinds_of(planted([[helper_file("over"), over_lines]])) ==
    [["context", 2, 61000, 61000]]
  clean = planted([["p/c1ea0000-x.jsonl", clean_lines]])
  assert kinds_of(clean) == []
  assert ends_with?(door(clean, [])[:line], "🟢 no waste named")
end

test "an answer is priced by the cache it is written to, and is free when no call follows"
  a = {"paid" => true, "hour" => true, "tok" => 100, "later" => 5}
  assert carried(defaults, a) == 250
  assert carried(defaults, assoc(a, "hour", false)) == 175
  assert carried(defaults, assoc(a, "paid", false)) == 0
end

test "a context over the limit costs less after a hand-over when the work goes on"
  calls = map(
    fn(k)
      {
        "k" => k,
        "stamp" => "02-03 12:00",
        "again" => 400_000,
        "ctx" => 400_000 + k * 1000
      }
    end,
    range(0, 20)
  )
  w = first(
    over_limit(defaults, {"name" => "a", "start" => 40000, "calls" => calls})
  )
  assert w[:count] == 20
  assert w[:units] == 800_000
  assert round_to(w[:remedy], 0) == 149_000
  small = {"k" => 0, "stamp" => "02-03 12:00", "again" => 1, "ctx" => 300_000}
  assert over_limit(
    defaults,
    {"name" => "a", "start" => 40000, "calls" => [small]}
  ) == []
end

test "the default answer is under 300 tokens and holds the three dearest first; the whole names every session, helper and waste", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  w = planted(
    [
      ["p/c1ea0000-x.jsonl", clean_lines],
      [helper_file("wait"), waiting_lines],
      [helper_file("large"), large_lines],
      [helper_file("read"), read_lines_twice],
      [helper_file("row"), row_lines],
      [helper_file("over"), over_lines]
    ]
  )
  short = door(w, [])[:line]
  assert moji::size(short) <= 1200
  ls = split(short, line_break)
  assert starts_with?(ls[0], "last 24 h: 1 sessions, 5 helpers, ")
  assert starts_with?(
    ls[3],
    "1. long wait with a large context ×2: 163k, with the remedy 81k; 5e550000/wait 02-03 13:16, 67 min"
  )
  assert starts_with?(ls[5], "2. context over the limit ×2: 61k")
  assert starts_with?(ls[7], "3. large answer ×1: 15k")
  assert contains?(ls[7], "10k read again 2 times: Bash make all")
  assert not contains?(short, "small calls")
  full = door(w, ["--full"])[:line]
  assert contains?(full, "small calls in a row ×1: 6k, with the remedy 2k")
  assert contains?(full, "do: one call, or all in one turn")
  assert contains?(full, "c1ea0000")
  assert contains?(full, "5e550000/row")
end

test "nothing of a transcript is told but a tool and 60 characters of a command, its secrets masked", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  commands = [
    "curl -H 'Authorization: Bearer hush1' x",
    "curl https://me:hush2@host/tea",
    "TEA_TOKEN=hush3 make",
    "tea --password hush4 brew",
    "tea ghp_hush5hush5 brew",
    "tea hush6hush6hush6hush6hush6 brew",
    "make the tea and carry it through the garden to the old house HIDDEN"
  ]
  lines = flat_map(
    retsu::enumerate(commands),
    fn(p)
      flat_map(
        [1, 2],
        fn(i)
          turn(
            "s#{first(p)}_#{i}",
            first(p) * 20 + i,
            {again: 20000},
            [bash("su#{first(p)}_#{i}", p[1], text_of_tokens("PRIVATE", 300))]
          )
        end
      )
    end
  )
  w = planted([[helper_file("mask"), lines]])
  all = "#{door(w, ["--json"])[:line]}#{door(w, ["--full"])[:line]}"
  assert not contains?(all, "PRIVATE")
  assert not contains?(all, "HIDDEN")
  assert not contains?(all, "hush")
  shown = map((x) -> x["shown"], first(told(w, [])["lanes"])["wastes"])
  assert member?("Bash TEA_TOKEN=*** make", shown)
  assert member?("Bash tea --password *** brew", shown)
  assert member?("Bash curl https://***@host/tea", shown)
end

test "reads_only_sql: a line only reads when each of its parts does", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  read_only = fn(command)
    as_json(
      first(
        kueri::rows(
          "SELECT #{reads_only_sql(defaults)} AS r FROM (SELECT 'Bash' AS tool, #{quote_str(command)} AS command)"
        )
      ),
      "r"
    )
  end
  assert read_only("cd /a && git log --oneline | head -3")
  assert read_only("rg \"a|b\" src 2>/dev/null; ls")
  assert not read_only("ls; rm x")
  assert not read_only(unlines(["ls", "rm x"]))
  assert not read_only("cat a > b")
  assert not read_only("echo $(rm x)")
  assert not read_only("git push")
end

test "the window, the text of a path and the settings are obeyed; several days are told one by one", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  w = planted(
    [[helper_file("wait"), waiting_lines], ["p/c1ea0000-x.jsonl", clean_lines]]
  )
  later = assoc(w, :now, NOON + 24 * 3_600_000 + 1000 * 1000)
  assert told(later, [])["calls"] == 1
  assert told(later, %w[--days 2])["calls"] == 14
  assert told(w, %w[--session c1ea])["calls"] == 11
  patient = assoc(
    w,
    :settings,
    merge(w.settings, {"tokens_wait_context" => 65000})
  )
  assert kinds_of(patient) == [["wait", 1, 87500, 62500]]
  assert trend(defaults, [], []) == []
end

test "trend and head_lines: each day with its price and its dearest waste"
  c = fn(stamp)
    {
      "stamp" => stamp,
      "gap" => 0,
      "fresh" => 1000,
      "w5" => 0,
      "w1" => 0,
      "again" => 0,
      "out" => 0,
      "ctx" => 1000
    }
  end
  lanes = [{"calls" => [c("02-04 01:00"), c("02-03 01:00"), c("02-04 02:00")]}]
  t = trend(
    defaults,
    lanes,
    [{kind: :wait, stamp: "02-04 01:00", count: 1, units: 5, remedy: 1}]
  )
  assert t ==
    [
      {day: "02-03", units: 1000, top: nil},
      {day: "02-04", units: 2000, top: :wait}
    ]
  r = merge(report(defaults, {"broken" => 3, "lanes" => []}, 2), {trend: t})
  assert head_lines(r)[2] == "⚠️ 3 broken lines left out"
  assert head_lines(r)[3] == "days: 02-03 1k, 02-04 2k (wait)"
end

test "the door: a wrong word is refused, help is told, a missing directory is exit 2 and an empty one a plain nothing", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  w = planted([])
  assert door(w, ["--nope"])[:status] == 64
  assert door(w, %w[--days 0])[:status] == 64
  assert contains?(door(w, ["--help"])[:line], "--session")
  assert contains?(door(w, [])[:line], "0 sessions, 0 helpers, 0 calls")
  gone = assoc(
    w,
    :settings,
    merge(w.settings, {"tokens_dir" => "/no/such/place"})
  )
  assert door(gone, [])[:status] == 2
  assert contains?(door(gone, [])[:err], "/no/such/place")
end

test "host reads its limits from the environment", {
  kind: :integration,
  allow: %i[clock environment filesystem]
}
  assert host.settings["tokens_wait_s"] == 300
  assert host[:now] > NOON
end

test "stamp_of"
  assert stamp_of(61) == "2026-02-03T12:01:01.000Z"
end
