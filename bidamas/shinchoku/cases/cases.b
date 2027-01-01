@moduledoc """
cases (事例) — whether what we wrote down helps: questions that were answered wrongly once, each with its right answer, asked with our pages and without them.

A set of cases is a blue file with a `@moduledoc` ("NAME: what the questions
are about. Where the pages are") and one definition, `cases`, a list of
literal records. It is read as data and never run. A case holds the answer
that was wrong then and the right one, and the words that tell them apart, so
the judge is code: it must pass the right answer and refuse the wrong one
before it may judge another. Every answer is a line in a store on this
machine, and a question whose text, pages and asker are the same is not paid
for twice.

    graded({holds: ["warm"]}, "It is Warm.") #=> {right: true, missing: [], wrongly: []}
"""

use("hikisuu", [:outcome])
use("hizuke", [:rfc3339_of_ms])
use("junjo", [:sort_stable_by])
use("kazu", [:max])
use("kyohi", [:exit_status])

use("moji", %i[includes is_blank lower squish take_chars words])

use(
  "retsu",
  %i[count_where find_first first flat_map is_empty reject second size]
)

use("ronri", [:every])
use("settei", %i[merge resolve])
use("shinchoku/genjou", %i[ask errs fake reading? says])

use("shinchoku/rinen", %i[day earlier? ended? erased_forms listed records_in])

use("shinchoku/road", %i[heading name_of page_path table_cell twice])
use("shuugou", [:unique])

FIELDS = %i[id asks right wrong holds lacks docs from since seen serves ended]

NEEDED = %i[id asks right wrong from since seen]

ARMS = %w[without with]

@doc """
folded: a text as the judge reads it: small letters, one blank between words.

    folded("  Two\n Words ") #=> "two words"
"""
def folded(text)
  lower(squish(to_s(text)))
end

@doc """
ways_of: one thing an answer has to hold, as the list of ways to say it.

    ways_of("warm") #=> ["warm"]
    ways_of(["warm", "hot"]) #=> ["warm", "hot"]
"""
def ways_of(item)
  if list?(item)
    map(to_s, item)
  else
    [to_s(item)]
  end
end

@doc """
graded: an answer judged by code: right when it says each thing it has to hold in one of its ways, and nothing that only a wrong answer says.

    graded({holds: [["warm", "hot"]], lacks: ["cold"]}, "hot, never cold")[:wrongly] #=> ["cold"]
    graded({holds: ["warm", "slow"]}, "warm")[:missing] #=> ["slow"]
"""
def graded(c, answer)
  text = folded(answer)
  missing = map(
    (i) -> join(ways_of(i), " / "),
    reject(
      (i) -> any?((w) -> includes(text, folded(w)), ways_of(i)),
      listed(c, :holds)
    )
  )
  wrongly = filter(
    (w) -> includes(text, folded(w)),
    map(to_s, listed(c, :lacks))
  )
  {
    right: not is_blank(text) and is_empty(missing) and is_empty(wrongly),
    missing:,
    wrongly:
  }
end

@doc """
set_of: a set of cases from its file, its text and its text after type erasure; raises when it defines none.
"""
def set_of(path, text, erased)
  name = name_of(path)
  held = map(
    (r) -> assoc(r, :key, "#{name}:#{to_s(r[:id])}"),
    records_in(read_forms(erased), "cases")
  )
  if is_empty(held)
    raise(:parse_error, "it defines no `cases`")
  end
  merge(heading(text), {name:, path:, cases: held})
end

@doc """
root_of: the directory of the project a set stands in.

    root_of("/r/cases/tea.b") #=> "/r"
"""
def root_of(path)
  path_dirname(path_dirname(path))
end

@doc """
set_at: the set in a file, with the pages its cases name; raises with the file's name when it cannot be read.
"""
def set_at(world, path)
  held = (world.file)(path)
  if held[:text].nil?
    raise(:not_found, "#{path}: #{held[:why] or "there is no such set"}")
  end
  erased = erased_forms(world, path)
  begin
    s = set_of(path, held[:text], erased)
    pages = map(
      (d) -> [d, (world.file)(path_join(root_of(path), d))[:text]],
      unique(flat_map(s[:cases], (c) -> map(to_s, listed(c, :docs))))
    )
    merge(s, {pages:, page: (world.file)(page_path(path))[:text]})
  rescue e
    raise(:parse_error, "#{path}: #{squish(e.message)}")
  end
end

@doc """
page_text: the text of a page a case names, or nil when there is none.

    page_text({pages: [["docs/TEA.md", "warm"]]}, "docs/TEA.md") #=> "warm"
    page_text({pages: []}, "docs/TEA.md") #=> nil
"""
def page_text(s, doc)
  hit = find_first((p) -> first(p) == to_s(doc), s[:pages])
  if hit != nil
    second(hit)
  end
end

@doc """
shape_findings: what is wrong with a case as it is written.
"""
def shape_findings(c)
  keys = reject((k) -> k == :key, map(first, map_entries(c)))
  append(
    map(
      (k) -> "it has no `#{to_s(k)}`",
      filter((k) -> is_blank(to_s(get(c, k))), NEEDED)
    ),
    map(
      (k) -> "`#{to_s(k)}` is no field of a case",
      reject((k) -> member?(k, FIELDS), keys)
    ),
    map(
      (k) -> "`#{to_s(k)}` is not a list",
      filter(
        (k) -> get(c, k) != nil and not list?(get(c, k)),
        %i[holds lacks docs serves]
      )
    ),
    if is_empty(listed(c, :holds))
      ["it has no `holds`: the words only a right answer has"]
    else
      []
    end,
    if c[:ended] != nil and
        (
          not map?(c[:ended]) or
          day(c[:ended][:on]).nil? or
          is_blank(to_s(c[:ended][:why]))
        )
      ["`ended` holds the day `on` and the reason `why`"]
    else
      []
    end
  )
end

@doc """
day_findings: the days of a case that are no days, or stand in the wrong order.

    day_findings({since: "2026-02-03", seen: "2026-02-02"}) #=> ["`seen` 2026-02-02 lies before `since` 2026-02-03"]
"""
def day_findings(c)
  given = reject(
    (r) -> is_blank(to_s(second(r))),
    [["since", c[:since]], ["seen", c[:seen]]]
  )
  wrong = filter((r) -> day(second(r)).nil?, given)
  if not is_empty(wrong)
    map((r) -> "`#{first(r)}` is no day: #{to_s(second(r))}", wrong)
  elsif size(given) == 2 and earlier?(c[:seen], c[:since])
    ["`seen` #{c[:seen]} lies before `since` #{c[:since]}"]
  else
    []
  end
end

@doc """
judge_findings: where the judge of a case cannot be trusted: it refuses the right answer, it passes the wrong one, or the question already says what is asked.
"""
def judge_findings(c)
  if is_empty(listed(c, :holds)) or
      any?((k) -> is_blank(to_s(get(c, k))), NEEDED)
    []
  else
    right = graded(c, c[:right])
    append(
      if right[:right]
        []
      else
        [
          "its judge refuses its own right answer: #{join(append(map((m) -> "no `#{m}`", right[:missing]), map((w) -> "it says `#{w}`", right[:wrongly])), ", ")}"
        ]
      end,
      if graded(c, c[:wrong])[:right]
        ["its judge passes the answer that was wrong"]
      else
        []
      end,
      if graded(c, c[:asks])[:right]
        ["the question gives its answer away"]
      else
        []
      end
    )
  end
end

@doc """
findings: every law the sets break, one sentence each.
"""
def findings(all)
  append(
    flat_map(
      all,
      fn(s)
        flat_map(
          s[:cases],
          fn(c)
            map(
              (f) -> "❌ #{c[:key]}: #{f}",
              append(
                shape_findings(c),
                day_findings(c),
                judge_findings(c),
                map(
                  (d) -> "its page #{to_s(d)} is not there",
                  filter((d) -> page_text(s, d).nil?, listed(c, :docs))
                )
              )
            )
          end
        )
      end
    ),
    map(
      (k) -> "❌ #{k}: it stands twice",
      twice(flat_map(all, (s) -> map((c) -> c[:key], s[:cases])))
    )
  )
end

@doc """
page: the page of a set: what is asked, what is right, what went wrong then and which pages teach it.
"""
def page(s)
  standing = reject(ended?, s[:cases])
  over = filter(ended?, s[:cases])
  file = path_basename(s[:path])
  join_lines(
    append(
      [
        "# #{s[:name]}: #{s[:goal]}",
        "",
        "Rendered by `shinchoku cases render #{file}`, never edited. #{s[:design]}",
        "",
        "How they stand today: `shinchoku cases results #{file}`.",
        "",
        "| case | asked | right | it went wrong | taught by |",
        "|---|---|---|---|---|"
      ],
      map(
        fn(c)
          "| **#{to_s(c[:id])}** | #{table_cell(c[:asks], 200)} | #{table_cell(c[:right], 200)} | #{table_cell(c[:from], 160)} | #{taught_by(c)} |"
        end,
        standing
      ),
      if is_empty(over)
        []
      else
        append(
          ["", "## What ended", "", "| | was | why |", "|---|---|---|"],
          map(
            fn(c)
              "| ➖ | #{to_s(c[:id])} | #{table_cell(to_s(c[:ended][:why]), 200)} |"
            end,
            over
          )
        )
      end,
      [""]
    )
  )
end

@doc """
taught_by: the pages of a case as links from the page of its set, or that none teaches it yet.

    taught_by({docs: ["docs/TEA.md"]}) #=> "[TEA.md](../docs/TEA.md)"
    taught_by({}) #=> "➖ nothing yet"
"""
def taught_by(c)
  docs = map(to_s, listed(c, :docs))
  if is_empty(docs)
    "➖ nothing yet"
  else
    join(map((d) -> "[#{path_basename(d)}](../#{d})", docs), ", ")
  end
end

@doc """
render: the page written beside the set, or with `check` compared with what stands there.
"""
def render(world, s, check)
  text = page(s)
  if not check
    (world.write)(page_path(s[:path]), text)
    {status: 0, line: "written: #{page_path(s[:path])}"}
  elsif s[:page] == text
    {status: 0, line: "fresh: #{page_path(s[:path])}"}
  else
    {
      status: 1,
      line: "stale: #{page_path(s[:path])}; write it: shinchoku cases render #{s[:path]}"
    }
  end
end

@doc """
check: the answer of the laws: exit 1 and a line for each one broken, a stale page among them.
"""
def check(world, all)
  found = findings(all)
  lines = if is_empty(found)
    map(
      (r) -> "❌ #{r[:line]}",
      filter((r) -> r[:status] != 0, map((s) -> render(world, s, true), all))
    )
  else
    found
  end
  if is_empty(lines)
    {
      status: 0,
      line: "✅ #{to_s(size(flat_map(all, (s) -> s[:cases])))} cases hold the laws"
    }
  else
    {status: 1, line: join(lines, line_break)}
  end
end

@doc """
question: what is sent for a case in one arm: the pages first, since they change least, the question last.
"""
def question(s, c, arm)
  asked = join_lines(
    [
      "Answer in at most four sentences. When you do not know, say that you do not know.",
      "",
      "Question: #{squish(to_s(c[:asks]))}"
    ]
  )
  if arm == "without"
    asked
  else
    given = map(
      fn(d)
        join_lines(["<page name=\"#{to_s(d)}\">", page_text(s, d), "</page>"])
      end,
      listed(c, :docs)
    )
    join_lines(
      [
        "These are pages of the project the question is about.",
        "",
        join(given, unlines(["", ""])),
        "",
        asked
      ]
    )
  end
end

@doc """
arms_of: the arms a case is asked in: without pages always, with them when a page teaches it.

    arms_of({docs: []}) #=> ["without"]
"""
def arms_of(c)
  if is_empty(listed(c, :docs))
    ["without"]
  else
    ARMS
  end
end

@doc """
print_of: the digest of an asker and what it is sent: an equal one was paid for already.
"""
def print_of(asker, sent)
  join(take(32, chars(blake3_hex(join_lines([join(asker, " "), sent])))), "")
end

@doc """
kept: the answers in the store, one record for each line that reads as one.
"""
def kept(world)
  reject(
    (r) -> not map?(r),
    map(
      (l) -> json_read(l) rescue nil,
      reject(
        is_blank,
        split((world.file)(world.store)[:text] or "", line_break)
      )
    )
  )
end

@doc """
runs_of: what is to be asked, each as its case, its arm, what is sent and its print, in the order of the files.
"""
def runs_of(world, all)
  flat_map(
    all,
    fn(s)
      flat_map(
        reject(ended?, s[:cases]),
        fn(c)
          map(
            fn(arm)
              sent = question(s, c, arm)
              {c:, arm:, sent:, print: print_of(world.asker, sent)}
            end,
            arms_of(c)
          )
        end
      )
    end
  )
end

@doc """
asked: the cases asked, each in its arms, until every one has `tries` answers or `most` questions were put. Each answer is kept before the next is asked.
"""
def asked(world, all, o)
  broken = findings(all)
  if not is_empty(broken)
    {status: 1, line: join(broken, line_break)}
  elsif is_empty(world.asker)
    {
      status: exit_status(:usage),
      err: "no asker: set SHINCHOKU_ASKER to the program that answers, its words apart; the question is its last word"
    }
  else
    chosen = filter(
      fn(r)
        is_blank(o[:only]) or member?(o[:only], [r[:c][:key], to_s(r[:c][:id])])
      end,
      runs_of(world, all)
    )
    if is_empty(chosen)
      {status: 1, err: "no case #{o[:only]}"}
    else
      had = kept(world)
      open = flat_map(
        chosen,
        fn(r)
          n = count_where((k) -> k["print"] == r[:print], had)
          map((_i) -> r, range(0, max(0, o[:tries] - n)))
        end
      )
      failed = filter(
        (f) -> f != nil,
        map((r) -> put(world, r), take(o[:most], open))
      )
      left = size(open) - size(take(o[:most], open))
      merge(
        results(world, all),
        {
          err: if not is_empty(failed) or left > 0
            join(
              append(
                failed,
                if left > 0
                  [
                    "#{to_s(left)} questions are left: ask again, or raise --most"
                  ]
                else
                  []
                end
              ),
              line_break
            )
          end
        }
      )
    end
  end
end

@doc """
put: one question put and its answer kept as a line of the store, or why there is none.
"""
def put(world, r)
  out = ask(world, append(world.asker, [r[:sent]]), first(world.asker))
  if reading?(out)
    "❔ #{r[:c][:key]} #{r[:arm]}: no answer: #{out[:why]}"
  else
    (world.add)(
      world.store,
      json_stringify(
        {
          "at" => (world.stamp)(),
          "case" => r[:c][:key],
          "arm" => r[:arm],
          "print" => r[:print],
          "asker" => join(world.asker, " "),
          "answer" => take_chars(out, 4000)
        }
      )
    )
    nil
  end
end

@doc """
meaning: what the two arms say together about the pages of a case; the arms are `{right, of}`, and one that was never asked is of none.

    meaning({right: 0, of: 1}, {right: 1, of: 1}) #=> "✅ the pages earn their place"
    meaning({right: 1, of: 1}, {right: 1, of: 1}) #=> "🟡 known without the pages"
"""
def meaning(without, with_)
  share = (a) -> a[:right] / a[:of]
  if without[:of] == 0 or with_[:of] == 0
    "➖ not asked both ways"
  elsif share(with_) < share(without)
    "❌ the pages mislead"
  elsif share(without) == 1
    "🟡 known without the pages"
  elsif share(with_) > share(without)
    "✅ the pages earn their place"
  else
    "❌ the pages do not teach it"
  end
end

@doc """
tally: how many answers of one arm of a case are right, judged now from the answers in the store, so a better judge judges the old answers too.
"""
def tally(had, runs, c, arm)
  r = find_first((x) -> x[:c][:key] == c[:key] and x[:arm] == arm, runs)
  rows = if r.nil?
    []
  else
    filter((k) -> k["print"] == r[:print], had)
  end
  {
    right: count_where((k) -> graded(c, k["answer"])[:right], rows),
    of: size(rows)
  }
end

@doc """
results: how the cases stand by the answers of this asker to the questions and pages as they are now: a page that changed is asked again, never believed.
"""
def results(world, all)
  had = kept(world)
  runs = runs_of(world, all)
  rows = map(
    fn(c)
      without = tally(had, runs, c, "without")
      with_ = tally(had, runs, c, "with")
      {c:, without:, with_:, says: meaning(without, with_)}
    end,
    reject(ended?, flat_map(all, (s) -> s[:cases]))
  )
  shown = fn(a)
    if a[:of] == 0
      "-"
    else
      "#{to_s(a[:right])}/#{to_s(a[:of])}"
    end
  end
  {
    status: 0,
    line: join(
      append(
        map(
          fn(r)
            "#{r[:says]}: #{r[:c][:key]} (without #{shown(r[:without])}, with #{shown(r[:with_])})"
          end,
          rows
        ),
        [total_line(rows)]
      ),
      line_break
    )
  }
end

@doc """
total_line: the last line of the results: how many cases say what.
"""
def total_line(rows)
  says = map((r) -> r[:says], rows)
  join(
    map(
      (w) -> "#{to_s(count_where((x) -> x == w, says))} #{w}",
      sort_stable_by((w) -> -count_where((x) -> x == w, says), unique(says))
    ),
    " · "
  )
end

@doc """
show: one case whole, with the answers it got as its pages stand now.
"""
def show(world, all, id)
  hits = filter(
    (c) -> member?(id, [c[:key], to_s(c[:id])]),
    flat_map(all, (s) -> s[:cases])
  )
  if is_empty(hits)
    {
      status: 1,
      err: "no case #{id} in #{join(map((s) -> s[:name], all), ", ")}"
    }
  else
    had = kept(world)
    runs = runs_of(world, all)
    {
      status: 0,
      line: join(map((c) -> show_text(c, had, runs), hits), unlines([""]))
    }
  end
end

@doc """
show_text: the lines of `show` for one case.
"""
def show_text(c, had, runs)
  mine = filter((r) -> r[:c][:key] == c[:key], runs)
  join(
    append(
      [
        "#{c[:key]}: #{c[:asks]}",
        "   right: #{c[:right]}",
        "   wrong then: #{c[:wrong]}",
        "   from: #{c[:from]}",
        "   taught by: #{join(map(to_s, listed(c, :docs)), ", ")}"
      ],
      flat_map(
        mine,
        fn(r)
          map(
            fn(k)
              g = graded(c, k["answer"])
              "   #{if g[:right]
  "✅"
else
  "❌"
end} #{r[:arm]}: #{take_chars(squish(k["answer"]), 300)}"
            end,
            filter((k) -> k["print"] == r[:print], had)
          )
        end
      )
    ),
    line_break
  )
end

@doc """
host: the world of this machine: the philosophy's, with the program that answers (`SHINCHOKU_ASKER`), the store of answers (`SHINCHOKU_CASES_STORE`), how to add a line to it and the moment.
"""
def host()
  s = resolve(
    "shinchoku",
    {
      "asker" => "",
      "cases_store" => path_join(
        getenv("HOME", "/"),
        ".local/share/shinchoku/cases.jsonl"
      )
    },
    nil,
    (n) -> getenv(n)
  )
  merge(
    shinchoku::rinen::host,
    {
      asker: words(s["asker"]),
      store: s["cases_store"],
      add: fn(path, line)
        mkdir_p(path_dirname(path))
        append_file(path, unlines([line]))
      end,
      stamp: () -> rfc3339_of_ms(now_ms)
    }
  )
end

@doc """
verb_line: the words each verb takes, or nil for another verb.

    verb_line("walk") #=> nil
"""
def verb_line(verb)
  files = {name: :files, many: true, about: "a set of cases, FILE.b"}
  get(
    {
      "check" => {
        name: "shinchoku cases check",
        about: "a line for each law that is broken, and exit 1",
        positional: [files]
      },
      "show" => {
        name: "shinchoku cases show",
        about: "one case whole, with the answers it got",
        positional: [{name: :id, about: "ID or NAME:ID"}, files]
      },
      "results" => {
        name: "shinchoku cases results",
        about: "how the cases stand, without asking anything",
        positional: [files]
      },
      "ask" => {
        name: "shinchoku cases ask",
        about: "put the questions that have no answer yet, with the pages and without them",
        flags: {
          only: {default: "", about: "one case, ID or NAME:ID"},
          tries: {default: 1, about: "how many answers each question gets"},
          most: {default: 20, about: "how many questions this call may put"}
        },
        positional: [files]
      },
      "render" => {
        name: "shinchoku cases render",
        about: "write the page of a set beside it",
        flags: {
          check: {default: false, about: "write nothing, refuse a stale page"}
        },
        positional: [{name: :file, about: "a set of cases, FILE.b"}]
      }
    },
    verb
  )
end

def usage()
  join_lines(
    [
      "usage: shinchoku cases check FILE...",
      "       shinchoku cases show ID FILE...",
      "       shinchoku cases results FILE...",
      "       shinchoku cases ask [--only ID] [--tries N] [--most N] FILE...",
      "       shinchoku cases render FILE [--check]"
    ]
  )
end

@doc """
load: the sets of the files; raises when two files have one name.
"""
def load(world, files)
  all = map((f) -> set_at(world, f), unique(files))
  names = twice(map((s) -> s[:name], all))
  if not is_empty(names)
    raise(:invalid, "two files are the set #{first(names)}")
  end
  all
end

@doc """
answer: a verb's answer from the sets of its files.
"""
def answer(world, verb, opts)
  if verb == "render"
    render(world, set_at(world, opts[:file]), opts[:check])
  else
    all = load(world, opts[:files])
    if verb == "show"
      show(world, all, opts[:id])
    elsif verb == "results"
      results(world, all)
    elsif verb == "ask"
      asked(world, all, opts)
    else
      check(world, all)
    end
  end
end

@doc """
door: `shinchoku cases` with its words, answered as {status, line, err}; a set that cannot be read is exit 2.

    get(door({}, []), :status) #=> 64
"""
def door(world, args)
  verb = if not is_empty(args)
    first(args)
  end
  line = verb_line(verb)
  if line.nil?
    {status: exit_status(:usage), err: usage}
  else
    o = outcome(drop(1, args), line)
    if o[:kind] == :usage
      {status: o[:status], err: o[:text]}
    elsif o[:kind] != :run
      {status: 0, line: o[:text]}
    elsif verb != "render" and is_empty(o[:opts][:files])
      {status: exit_status(:usage), err: usage}
    else
      begin
        answer(world, verb, o[:opts])
      rescue e
        {status: 2, err: "shinchoku cases #{verb}: #{squish(e.message)}"}
      end
    end
  end
end

def case_text(id, rest)
  "{id: \"#{id}\", asks: \"how is the tea of #{id}?\", right: \"it is warm\", wrong: \"it is cold\", holds: [[\"warm\", \"hot\"]], lacks: [\"cold\"], from: \"a guest got cold tea, 2026-02-03\", since: \"2026-02-03\", seen: \"2026-02-10\"#{rest}}"
end

def set_text(name, held)
  unlines(
    [
      "@moduledoc \"\"\"",
      "#{name}: what guests ask. Pages: TEA.md",
      "\"\"\"",
      "",
      "def cases()",
      "  [",
      join(held, unlines([","])),
      "  ]",
      "end"
    ]
  )
end

@doc """
staged: a project on disk with one set and one page, read by the real parser, whose asker answers from rows and whose store is a file beside it.
"""
def staged(held, rows)
  dir = temp_dir("cases")
  mkdir_p(path_join(dir, "cases"))
  mkdir_p(path_join(dir, "docs"))
  write_program(path_join(dir, "cases/tea.b"), set_text("tea", held))
  write_file(path_join(dir, "docs/TEA.md"), "Tea is served warm.")
  played = fake(rows)
  merge(
    host,
    {
      dir:,
      asker: %w[oracle -p],
      store: path_join(dir, "store/cases.jsonl"),
      stamp: () -> "2026-03-01T00:00:00Z",
      run: fn(ms, argv)
        if first(argv) == self_exe
          exec_within(ms, *argv)
        else
          (played.run)(ms, argv)
        end
      end
    }
  )
end

def on_cases(world, args)
  door(
    world,
    map(
      fn(a)
        if ends_with?(a, ".b")
          path_join(path_join(world.dir, "cases"), a)
        else
          a
        end
      end,
      args
    )
  )
end

@doc """
judged: what `check` says of one set whose page was just written.
"""
def judged(held)
  w = staged(held, [])
  on_cases(w, %w[render tea.b])
  on_cases(w, %w[check tea.b])
end

test "a sound set holds the laws, and its page shows what is asked, what is right and which page teaches it", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  w = staged(
    [
      case_text("noon", ", docs: [\"docs/TEA.md\"]"),
      case_text("night", ""),
      case_text(
        "dawn",
        ", ended: {on: \"2026-02-20\", why: \"no guest comes then\"}"
      )
    ],
    []
  )
  assert includes(on_cases(w, %w[check tea.b])[:line], "stale:")
  assert on_cases(w, %w[render tea.b --check])[:status] == 1
  assert on_cases(w, %w[render tea.b])[:status] == 0
  assert on_cases(w, %w[render tea.b --check])[:status] == 0
  assert on_cases(w, %w[check tea.b])[:line] == "✅ 3 cases hold the laws"
  text = read_file(path_join(w.dir, "cases/tea.md"))
  assert includes(
    text,
    "| **noon** | how is the tea of noon? | it is warm | a guest got cold tea, 2026-02-03 | [TEA.md](../docs/TEA.md) |"
  )
  assert includes(text, "| ➖ nothing yet |")
  assert includes(text, "| ➖ | dawn | no guest comes then |")
  assert not includes(text, "**dawn**")
end

test "a judge that refuses the right answer, passes the wrong one or is answered by the question is refused", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  strict = judged([case_text("noon", ", docs: [\"docs/NONE.md\"]")])
  assert includes(
    strict[:line],
    "❌ tea:noon: its page docs/NONE.md is not there"
  )
  refuses = {
    asks: "how is it?",
    right: "it is mild",
    wrong: "it is cold",
    holds: ["warm"],
    from: "a",
    since: "2026-02-03",
    seen: "2026-02-03",
    id: "a"
  }
  assert judge_findings(refuses) ==
    ["its judge refuses its own right answer: no `warm`"]
  says_both = merge(refuses, {right: "warm, not cold", lacks: ["cold"]})
  assert judge_findings(says_both) ==
    ["its judge refuses its own right answer: it says `cold`"]
  assert judge_findings(
    merge(refuses, {right: "it is warm", wrong: "it is warm and cold"})
  ) == ["its judge passes the answer that was wrong"]
  assert judge_findings(
    merge(refuses, {right: "it is warm", asks: "is it warm?"})
  ) == ["the question gives its answer away"]
  assert judge_findings(merge(refuses, {right: "it is warm"})) == []
end

test "a case without a field, with one that is not known, or with days that run backward is refused", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  bare = judged(["{id: \"noon\", asks: \"how?\", since: \"2026-02-31\"}"])
  assert bare[:status] == 1
  assert every(
    (w) -> includes(bare[:line], w),
    [
      "it has no `right`",
      "it has no `wrong`",
      "it has no `from`",
      "it has no `holds`",
      "`since` is no day: 2026-02-31"
    ]
  )
  odd = judged(
    [
      case_text(
        "noon",
        ", grade: 1, docs: \"docs/TEA.md\", ended: {on: \"x\"}"
      ),
      case_text("night", ""),
      case_text("night", "")
    ]
  )
  assert includes(odd[:line], "`grade` is no field of a case")
  assert includes(odd[:line], "`docs` is not a list")
  assert includes(odd[:line], "`ended` holds the day `on` and the reason `why`")
  assert includes(odd[:line], "❌ tea:night: it stands twice")
end

test "each question is asked with the pages and without them, kept, and not paid for twice", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  w = staged(
    [
      case_text("noon", ", docs: [\"docs/TEA.md\"]"),
      case_text("night", ""),
      case_text("dawn", ", ended: {on: \"2026-02-20\", why: \"gone\"}")
    ],
    [
      ["Tea is served warm.", [says("It is WARM.")]],
      ["tea of noon", [says("I do not know.")]],
      ["tea of night", [says("It is hot.")]]
    ]
  )
  first_time = on_cases(w, %w[ask tea.b])
  assert first_time[:status] == 0
  assert first_time[:err].nil?
  assert includes(
    first_time[:line],
    "✅ the pages earn their place: tea:noon (without 0/1, with 1/1)"
  )
  assert includes(
    first_time[:line],
    "➖ not asked both ways: tea:night (without 1/1, with -)"
  )
  assert not includes(first_time[:line], "dawn")
  assert size(kept(w)) == 3
  silent = merge(
    w,
    {run: w.run, add: (_p, _l) -> raise(:invalid, "paid twice")}
  )
  assert on_cases(silent, %w[ask tea.b])[:line] == first_time[:line]
  assert includes(
    on_cases(w, %w[show noon tea.b])[:line],
    "✅ with: It is WARM."
  )
  write_file(path_join(w.dir, "docs/TEA.md"), "Tea is served when it is ready.")
  assert includes(
    on_cases(w, %w[results tea.b])[:line],
    "➖ not asked both ways: tea:noon (without 0/1, with -)"
  )
  other = merge(w, {asker: ["sage"]})
  assert includes(
    on_cases(other, %w[results tea.b])[:line],
    "tea:noon (without -, with -)"
  )
end

test "a call puts no more questions than it may, says what is left, and names an asker that is silent", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  held = [
    case_text("noon", ", docs: [\"docs/TEA.md\"]"),
    case_text("night", "")
  ]
  w = staged(
    held,
    [["tea of night", [errs(1, "over the limit")]], ["tea", [says("warm")]]]
  )
  one = on_cases(w, %w[ask --most 1 tea.b])
  assert includes(one[:err], "2 questions are left")
  assert size(kept(w)) == 1
  rest_ = on_cases(w, %w[ask tea.b])
  assert includes(rest_[:err], "❔ tea:night without: no answer: over the limit")
  assert size(kept(w)) == 2
  again = on_cases(w, %w[ask --tries 3 --only noon tea.b])
  assert again[:err].nil?
  assert includes(again[:line], "tea:noon (without 3/3, with 3/3)")
  assert on_cases(w, %w[ask --only noon2 tea.b])[:status] == 1
  none = on_cases(merge(w, {asker: []}), %w[ask tea.b])
  assert none[:status] == exit_status(:usage)
  assert includes(none[:err], "SHINCHOKU_ASKER")
  broken = staged([case_text("noon", ", grade: 1")], [["tea", [says("warm")]]])
  assert on_cases(broken, %w[ask tea.b])[:status] == 1
  assert is_empty(kept(broken))
end

test "what both arms say together is the verdict on the pages"
  a = (right, of) -> {right:, of:}
  assert meaning(a(0, 2), a(0, 2)) == "❌ the pages do not teach it"
  assert meaning(a(1, 2), a(0, 2)) == "❌ the pages mislead"
  assert meaning(a(2, 2), a(1, 2)) == "❌ the pages mislead"
  assert meaning(a(2, 2), a(2, 2)) == "🟡 known without the pages"
  assert meaning(a(1, 2), a(2, 2)) == "✅ the pages earn their place"
  assert meaning(a(1, 2), a(1, 2)) == "❌ the pages do not teach it"
  assert meaning(a(1, 1), a(0, 0)) == "➖ not asked both ways"
end

test "the door refuses no verb, a wrong one and no file; what cannot be read is exit 2", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  w = staged([case_text("noon", "")], [])
  assert door(w, [])[:status] == exit_status(:usage)
  assert door(w, ["walk"])[:status] == exit_status(:usage)
  assert door(w, ["check"])[:status] == exit_status(:usage)
  assert door(w, %w[check --help])[:status] == 0
  assert door(w, %w[check --no])[:status] == exit_status(:usage)
  assert includes(
    door(w, %w[check /no/such/tea.b])[:err],
    "there is no such set"
  )
  write_program(
    path_join(w.dir, "cases/none.b"),
    unlines(["def other()", "  []", "end"])
  )
  none = on_cases(w, %w[check none.b])
  assert none[:status] == 2
  assert includes(none[:err], "it defines no `cases`")
  mkdir_p(path_join(w.dir, "more"))
  write_program(
    path_join(w.dir, "more/tea.b"),
    set_text("tea", [case_text("x", "")])
  )
  assert includes(
    get(
      door(
        w,
        [
          "check",
          path_join(w.dir, "cases/tea.b"),
          path_join(w.dir, "more/tea.b")
        ]
      ),
      :err
    ),
    "two files are the set tea"
  )
  assert on_cases(w, %w[show noon2 tea.b])[:status] == 1
end

test "the store of this machine gets its lines one after the other, and a torn one is passed over", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  dir = temp_dir("store")
  path = path_join(dir, "a/b.jsonl")
  h = host
  (h.add)(path, json_stringify({"case" => "a"}))
  (h.add)(path, "{torn")
  (h.add)(path, json_stringify({"case" => "b"}))
  assert map((r) -> r["case"], kept(merge(h, {store: path}))) == %w[a b]
  assert includes((h.stamp)(), "T")
end
