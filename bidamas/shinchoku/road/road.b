@moduledoc """
road (道) — the way to one wish: a list of steps, each with a proof and the steps it needs, asked for one step at a time.

A road is a blue file with a `@moduledoc` ("NAME: the goal. Where the design
is") and one definition, `steps`, a list of literal records. It is read as
data and never run. The state of a step is worked out from its proof and its
needs at each call and is stored nowhere: a proof is read at its source, and
one that cannot be read is not known, never done and never open. A need
written `ROAD:ID` is a step of another road, in the file `ROAD.b` beside.

    ends([{key: "a:x", needs: []}, {key: "a:y", needs: ["a:x"]}]) #=> ["a:y"]
"""

use("gurafu", %i[cycle cycle_text graph nodes reachable reverse subgraph])
use("hikisuu", [:outcome])
use("hizuke", [:is_valid_date])
use("junjo", [:sort_stable_by])
use("kyohi", [:exit_status])

use(
  "moji",
  %i[
    after_first
    before_first
    includes
    is_alnum
    is_blank
    is_digit
    squish
    strip_prefix
    strip_suffix
    take_chars
    truncate
    words
  ]
)

use(
  "retsu",
  %i[count_where find_first first flat_map is_empty last reject second size]
)

use("ronri", [:every])

use("settei", %i[merge resolve])

use(
  "shinchoku/genjou",
  %i[
    ask
    doc
    done
    errs
    fake
    pending
    read
    reading?
    says
    unknowable
    unread
    verdict_word
  ]
)

use("shuugou", [:unique])

FIELDS = %i[id says proof needs where price by seen said assumed serves]

TYPED = %i[done state status ready]

HELD = %i[done assumed]

@doc """
mark: the symbol of a state, the same in every answer and on the page.

    mark(:done) #=> "✅"
"""
def mark(state)
  get(
    {
      done: "✅",
      assumed: "⚠️",
      taken: "🔵",
      ready: "🟢",
      asks: "🟡",
      waits: "➖",
      unknown: "❔"
    },
    state
  )
end

@doc """
state_word: a state in words.

    state_word(:taken) #=> "in work"
    state_word(:done) #=> "done"
"""
def state_word(state)
  get(
    {taken: "in work", asks: "asks the operator", unknown: "not known"},
    state
  ) or to_s(state)
end

@doc """
value_of: the value a literal form writes; anything that would have to be run is refused.

    value_of(first(read_forms("(list 1 \"a\")"))) #=> [1, "a"]
"""
def value_of(form)
  if list?(form) and not is_empty(form)
    head = to_s(first(form))
    if head == "list"
      map(value_of, blue::rest(form))
    elsif head == "hash-map"
      pairs = chunked(blue::rest(form))
      reduce((acc, p) -> assoc(acc, first(p), value_of(second(p))), {}, pairs)
    else
      raise(
        :parse_error,
        "a road is data, and this would have to be run: #{head}"
      )
    end
  elsif symbol?(form)
    raise(:parse_error, "a road is data, and this is a name: #{to_s(form)}")
  else
    form
  end
end

@doc """
chunked: a flat list as its pairs.

    chunked([1, 2, 3, 4]) #=> [[1, 2], [3, 4]]
"""
def chunked(xs)
  retsu::chunk(xs, 2)
end

@doc """
name_of: the name of a road, from its file.

    name_of("/r/tea-house.b") #=> "tea-house"
"""
def name_of(path)
  strip_suffix(path_basename(path), ".b")
end

@doc """
heading: what a road's text says of itself before its steps: its name, the goal and where the design is.

    heading("@moduledoc \"\"\"\ntea: a house for tea. Design: TEA.md\n\"\"\"") #=> {called: "tea", goal: "a house for tea", design: "Design: TEA.md"}
"""
def heading(text)
  said = squish(before_first(after_first(text, "@moduledoc \"\"\""), "\"\"\""))
  about = after_first(said, ": ")
  {
    called: before_first(said, ":"),
    goal: strip_suffix(before_first(about, ". "), "."),
    design: if includes(about, ". ")
      after_first(about, ". ")
    else
      ""
    end
  }
end

@doc """
full_need: a need of a road's step as the key of the step it names.

    full_need("tea", "roof") #=> "tea:roof"
    full_need("tea", "garden:path") #=> "garden:path"
"""
def full_need(road, need)
  if includes(need, ":")
    need
  else
    "#{road}:#{need}"
  end
end

@doc """
step_of: a record as a step of its road, with its key, its needs as keys, and the record as it was written.

    step_of("tea", {id: "roof"})[:key] #=> "tea:roof"
"""
def step_of(road, record)
  needs = if list?(record[:needs])
    record[:needs]
  else
    []
  end
  merge(
    {says: "", proof: "", where: "", price: "", by: ""},
    merge(
      record,
      {
        road:,
        key: "#{road}:#{to_s(record[:id])}",
        needs: map((n) -> full_need(road, to_s(n)), needs),
        record:
      }
    )
  )
end

@doc """
road_of: a road from its file, its text and its text after type erasure; raises when the steps are not a list of literal records.
"""
def road_of(path, text, erased)
  name = name_of(path)
  form = find_first(
    fn(f)
      list?(f) and
        size(f) == 3 and
        list?(second(f)) and
        to_s(first(second(f))) == "steps"
    end,
    read_forms(erased)
  )
  if form.nil?
    raise(:parse_error, "it defines no `steps`")
  end
  records = value_of(last(form))
  if not list?(records) or not every(map?, records)
    raise(:parse_error, "`steps` is not a list of records")
  end
  merge(
    heading(text),
    {name:, path:, steps: map((r) -> step_of(name, r), records)}
  )
end

@doc """
host: the world of this machine: genjou's, with where the checkouts are (`SHINCHOKU_CODE`, `~/code/github`), whose come first (`SHINCHOKU_OWNERS`, every owner when unset), and how to see and write a file.
"""
def host()
  s = resolve(
    "shinchoku",
    {"code" => path_join(getenv("HOME", "/"), "code/github"), "owners" => ""},
    nil,
    (n) -> getenv(n)
  )
  merge(
    shinchoku::genjou::host,
    {
      code: s["code"],
      owners: words(s["owners"]),
      there: path_exists,
      write: (path, text) -> write_file(path, text)
    }
  )
end

@doc """
road_at: the road in a file; raises with the file's name when it cannot be read.
"""
def road_at(world, path)
  held = (world.file)(path)
  if held[:text].nil?
    raise(:not_found, "#{path}: #{held[:why] or "there is no such road"}")
  end
  erased = ask(world, [self_exe, "erase", path], "blue erase")
  if reading?(erased)
    raise(:parse_error, "#{path}: #{erased[:why]}")
  end
  begin
    road_of(path, held[:text], erased)
  rescue e
    raise(:parse_error, "#{path}: #{squish(e.message)}")
  end
end

@doc """
named_roads: the roads that the needs of a road name, itself left out.

    named_roads({name: "a", steps: [{needs: ["a:x", "b:y"]}]}) #=> ["b"]
"""
def named_roads(road)
  reject(
    (n) -> n == road[:name],
    unique(
      map((n) -> before_first(n, ":"), flat_map(road[:steps], (s) -> s[:needs]))
    )
  )
end

@doc """
beside: the files of the roads that are needed and not read yet; one that is not there is left out, and its steps are then unknown needs.
"""
def beside(world, roads)
  have = map((r) -> r[:name], roads)
  wanted = flat_map(
    roads,
    fn(r)
      map(
        (n) -> path_join(path_dirname(r[:path]), "#{n}.b"),
        reject((n) -> member?(n, have), named_roads(r))
      )
    end
  )
  filter(world.there, unique(wanted))
end

@doc """
with_beside: the roads read, and the ones beside them that they need, until none is missing.
"""
def with_beside(world, roads)
  files = beside(world, roads)
  if is_empty(files)
    roads
  else
    with_beside(
      world,
      append(roads, map((f) -> assoc(road_at(world, f), :asked, false), files))
    )
  end
end

@doc """
load: the roads of the files, `asked`, and after them the roads they need; raises when two files have one name.
"""
def load(world, files)
  roads = map((f) -> assoc(road_at(world, f), :asked, true), unique(files))
  names = map((r) -> r[:name], roads)
  twice = find_first((n) -> count_where((m) -> m == n, names) > 1, names)
  if twice != nil
    raise(:invalid, "two files are the road #{twice}")
  end
  with_beside(world, roads)
end

@doc """
all_steps: the steps of every road, in order.

    all_steps([{steps: [1]}, {steps: [2]}]) #=> [1, 2]
"""
def all_steps(roads)
  flat_map(roads, (r) -> r[:steps])
end

@doc """
dated?: whether a text names a day.

    dated?("seen on 2026-02-03, by two") #=> true
    dated?("seen on 2026-02-31") #=> false
"""
def dated?(text)
  any?(
    fn(w)
      parts = split(take_chars(w, 10), "-")
      size(parts) == 3 and
        every((p) -> p != "" and is_digit(p), parts) and
        moji::size(first(parts)) == 4 and
        is_valid_date(to_int(parts[0]), to_int(parts[1]), to_int(parts[2]))
    end,
    words(text)
  )
end

@doc """
proof_kind: the first word of a proof: `test`, `look`, `yes`, or the kind of a target.

    proof_kind("yes you may") #=> "yes"
    proof_kind("merged:a/b#1") #=> "merged"
"""
def proof_kind(proof)
  before_first(before_first(squish(proof), " "), ":")
end

@doc """
proof_problem: why a proof is in no known form, or nil.

    proof_problem("test shop TestTheDoorOpens") #=> nil
    proof_problem("test shop") #=> "a test is written `test REPO NAME`"
"""
def proof_problem(proof)
  kind = proof_kind(proof)
  n = size(words(proof))
  if kind == "test"
    if n < 3
      "a test is written `test REPO NAME`"
    end
  elsif kind == "look" or kind == "yes"
    if n < 2
      "`#{kind}` says in words what is looked at or agreed"
    end
  else
    p = shinchoku::genjou::parse(squish(proof))[:problem]
    if p != nil
      "#{p}; or test, look, yes"
    end
  end
end

@doc """
pattern: a test's name as the lines that declare it in Go, Python, Rust, Ruby, JavaScript and Blue; a name in a comment, a list or a sentence is no test.

    includes(pattern("a b"), "a b") #=> true
"""
def pattern(name)
  plain = join(
    map(
      fn(c)
        if is_alnum(c) or c == "_" or c == " "
          c
        else
          "."
        end
      end,
      chars(name)
    ),
    ""
  )
  gap = "[[:space:]]"
  code = "^#{gap}*((pub|async|export)#{gap}+)*(func|def|fn|function)#{gap}+(\\([^)]*\\)#{gap}*)?#{plain}#{gap}*(\\(|$)"
  quoted = "^#{gap}*(test|it|t\\.Run)#{gap}*\\(?#{gap}*[\"'`]#{plain}[\"'`]"
  "#{code}|#{quoted}"
end

@doc """
checkouts: the directories that hold a checkout of a repo, `REPO` or `OWNER/REPO`, the owners asked first standing first; or a reading that says why they cannot be listed.
"""
def checkouts(world, repo)
  owners = if includes(repo, "/")
    [before_first(repo, "/")]
  elsif not is_empty(world.owners)
    world.owners
  else
    listed = ask(world, ["ls", "-1", world.code], "ls #{world.code}")
    if reading?(listed)
      listed
    else
      words(listed)
    end
  end
  if reading?(owners)
    owners
  else
    name = last(split(repo, "/"))
    filter(
      (d) -> (world.there)(path_join(d, ".git")),
      map((o) -> path_join(path_join(world.code, o), name), owners)
    )
  end
end

@doc """
read_test: whether a test is declared on the default branch of its repo, as the local checkout last fetched it. No branch is switched and nothing is fetched.
"""
def read_test(world, proof)
  ws = words(proof)
  repo = ws[1]
  name = join(drop(2, ws), " ")
  dirs = checkouts(world, repo)
  if reading?(dirs)
    dirs
  elsif is_empty(dirs)
    unknowable("no checkout of #{repo} under #{world.code}", "git")
  elsif size(dirs) > 1 and is_empty(world.owners)
    unknowable(
      "more than one owner has #{repo}: #{join(dirs, ", ")}; write OWNER/REPO",
      "git"
    )
  else
    grep_test(world, first(dirs), name)
  end
end

@doc """
grep: the files of a ref that hold a text or a pattern, [] when none does, or a reading that says why git did not look.
"""
def grep(world, dir, words, ref, paths)
  source = "git grep in #{dir}"
  cap = (world.run)(
    60000,
    append(["git", "-C", dir, "grep", "-l"], words, [ref, "--"], paths)
  )
  if cap.status == 0
    map(
      (l) -> strip_prefix(l, "#{ref}:"),
      reject(is_blank, split(cap.stdout, line_break))
    )
  elsif cap.status == 1 and squish(cap.stderr) == ""
    []
  else
    unread("git grep: #{squish(cap.stderr)}", source)
  end
end

@doc """
grep_test: the reading of one test's name in one checkout. The name is looked for as plain text first, since a pattern over a large repo takes many times as long, and the lines that declare it only in the files that have it.
"""
def grep_test(world, dir, name)
  source = "git grep in #{dir}"
  head = ask(
    world,
    ["git", "-C", dir, "symbolic-ref", "--short", "refs/remotes/origin/HEAD"],
    source
  )
  if reading?(head)
    head
  else
    ref = squish(head)
    near = grep(world, dir, ["-F", "-e", name], ref, %w[. :!*.md])
    found = if reading?(near) or is_empty(near)
      near
    else
      grep(world, dir, ["-E", "-e", pattern(name)], ref, near)
    end
    if reading?(found)
      found
    elsif not is_empty(found)
      done("declared in #{first(found)} on #{ref}", source)
    else
      at = ask(
        world,
        ["git", "-C", dir, "log", "-1", "--format=%h of %cs", ref],
        source
      )
      if reading?(at)
        at
      else
        pending("no such test on #{ref} (#{squish(at)})", source)
      end
    end
  end
end

@doc """
worded: the reading of a proof that is a person's word: it holds when the words are there with their day.

    worded(nil, "seen")[:verdict] #=> :pending
    worded("all well, 2026-02-03", "seen")[:verdict] #=> :done
"""
def worded(text, field)
  if text.nil? or is_blank(to_s(text))
    pending("the step has no `#{field}`", field)
  elsif not dated?(to_s(text))
    pending("`#{field}` names no day", field)
  else
    done(to_s(text), field)
  end
end

@doc """
proof_reading: the reading of a step's proof at its source, once.
"""
def proof_reading(world, s)
  kind = proof_kind(s[:proof])
  problem = proof_problem(s[:proof])
  if problem != nil
    unknowable(problem, "the road")
  elsif kind == "test"
    begin
      read_test(world, s[:proof])
    rescue e
      unread(squish(e.message), "git")
    end
  elsif kind == "look"
    worded(s[:seen], "seen")
  elsif kind == "yes"
    worded(s[:said], "said")
  else
    read(world, shinchoku::genjou::parse(squish(s[:proof])), nil)
  end
end

@doc """
needs_graph: the needs as edges, from a step to each step it needs.

    reachable(needs_graph([{key: "b", needs: ["a"]}]), "b") #=> ["a"]
"""
def needs_graph(steps)
  graph(
    flat_map(steps, (s) -> map((n) -> [s[:key], n], s[:needs])),
    {nodes: map((s) -> s[:key], steps)}
  )
end

@doc """
ends: the keys of the last steps, the ones no step needs.

    ends([{key: "x", needs: []}]) #=> ["x"]
"""
def ends(steps)
  needed = flat_map(steps, (s) -> s[:needs])
  reject((k) -> member?(k, needed), map((s) -> s[:key], steps))
end

@doc """
own_state: the state a proof alone gives a step: done, assumed, not known, or nil while it is open.

    own_state({}, {verdict: :unknown}) #=> :unknown
    own_state({assumed: "no time"}, {verdict: :pending}) #=> :assumed
"""
def own_state(s, reading)
  if reading[:verdict] == :done
    :done
  elsif s[:assumed] != nil and not is_blank(to_s(s[:assumed]))
    :assumed
  elsif reading[:verdict] == :unknown
    :unknown
  end
end

@doc """
holds?: whether a state lets the steps behind it start.

    holds?(:assumed) #=> true
    holds?(:unknown) #=> false
"""
def holds?(state)
  member?(state, HELD)
end

@doc """
open_state: the state of a step whose proof is open: in work, waiting, asking the operator, or ready.

    open_state({by: "", proof: "yes go"}, []) #=> :asks
    open_state({by: "", proof: "yes go"}, ["a"]) #=> :waits
"""
def open_state(s, missing)
  if s[:by] != ""
    :taken
  elsif not is_empty(missing)
    :waits
  elsif proof_kind(s[:proof]) == "yes"
    :asks
  else
    :ready
  end
end

@doc """
weighed: every step with its reading, its state, the needs it still misses, and how many open steps wait behind it. A last step also misses every assumed step before it.
"""
def weighed(steps, readings)
  g = needs_graph(steps)
  back = reverse(g)
  final = ends(steps)
  own = reduce(
    (acc, p) -> assoc(acc, first(p)[:key], own_state(first(p), second(p))),
    {},
    retsu::zip(steps, readings)
  )
  map(
    fn(p)
      s = first(p)
      unpaid = if member?(s[:key], final)
        filter((k) -> get(own, k) == :assumed, reachable(g, s[:key]))
      else
        []
      end
      missing = unique(
        append(reject((n) -> holds?(get(own, n)), s[:needs]), unpaid)
      )
      behind = reject(
        (k) -> k == s[:key] or get(own, k) == :done,
        reachable(back, s[:key])
      )
      merge(
        s,
        {
          reading: second(p),
          state: get(own, s[:key]) or open_state(s, missing),
          missing:,
          opens: size(behind)
        }
      )
    end,
    retsu::zip(steps, readings)
  )
end

@doc """
asked_once: a world that puts the same question to a command one time and gives the same answer again, for one survey only.
"""
def asked_once(world)
  heard = cell({})
  assoc(
    world,
    :run,
    fn(ms, argv)
      question = join(argv, line_break)
      if get(cell_get(heard), question).nil?
        answer = (world.run)(ms, argv)
        cell_put(heard, assoc(cell_get(heard), question, answer))
      end
      get(cell_get(heard), question)
    end
  )
end

@doc """
survey: the roads with every step weighed, each proof read once.
"""
def survey(world, roads)
  steps = all_steps(roads)
  once = asked_once(world)
  known = weighed(steps, map((s) -> proof_reading(once, s), steps))
  map(
    (r) -> assoc(r, :steps, filter((s) -> s[:road] == r[:name], known)),
    roads
  )
end

@doc """
asked_steps: the steps of the roads that were asked for, not of those read beside them.

    asked_steps([{asked: true, steps: [1]}, {asked: false, steps: [2]}]) #=> [1]
"""
def asked_steps(roads)
  all_steps(filter((r) -> r[:asked], roads))
end

@doc """
in_state: the steps in a state, the one that opens most first, else in the order of the road.

    in_state([{state: :ready, opens: 1}, {state: :ready, opens: 2}], :ready)[0][:opens] #=> 2
"""
def in_state(steps, state)
  sort_stable_by((s) -> -s[:opens], filter((s) -> s[:state] == state, steps))
end

@doc """
named: the step with this key, or nil.

    named([{key: "a:x"}], "a:y") #=> nil
"""
def named(steps, key)
  find_first((s) -> s[:key] == key, steps)
end

@doc """
need_line: needs with their states, or `nothing`.

    need_line([], []) #=> "nothing"
"""
def need_line(steps, keys)
  if is_empty(keys)
    "nothing"
  else
    join(
      map(
        fn(k)
          n = named(steps, k)
          if n.nil?
            "#{k} ❌ no such step"
          else
            "#{k} #{mark(n[:state])} #{state_word(n[:state])}"
          end
        end,
        keys
      ),
      ", "
    )
  end
end

@doc """
operator_line: the decisions that wait for the operator, the one that opens most first.

    operator_line([]) #=> "🟡 waits for the operator: nothing"
"""
def operator_line(steps)
  asks = in_state(steps, :asks)
  "🟡 waits for the operator: #{if is_empty(asks)
  "nothing"
else
  join(map((s) -> "#{s[:key]} (opens #{to_s(s[:opens])})", asks), ", ")
end}"
end

@doc """
unknown_line: the steps whose proof could not be read, or nil when there is none.

    unknown_line([]) #=> nil
"""
def unknown_line(steps)
  dark = in_state(steps, :unknown)
  if not is_empty(dark)
    "❔ not known: #{join(map((s) -> s[:key], take(4, dark)), ", ")}#{if size(dark) > 4
  " and #{to_s(size(dark) - 4)} more"
else
  ""
end} (`show ID` says why)"
  end
end

@doc """
tally: how many steps stand in each state, the empty ones left out.

    tally([{state: :done}, {state: :done}]) #=> "✅ 2"
"""
def tally(steps)
  join(
    flat_map(
      %i[done assumed taken ready asks waits unknown],
      fn(st)
        n = count_where((s) -> s[:state] == st, steps)
        if n > 0
          ["#{mark(st)} #{to_s(n)}"]
        else
          []
        end
      end
    ),
    " "
  )
end

@doc """
next_text: the one step to do now, what it needs and its proof, at most 12 lines, then one line on what waits for the operator.
"""
def next_text(roads)
  steps = asked_steps(roads)
  ready = in_state(steps, :ready)
  body = if is_empty(ready)
    ["no step is ready and free: #{tally(steps)}"]
  else
    s = first(ready)
    [
      "#{mark(:ready)} #{s[:key]} (opens #{to_s(s[:opens])}, price #{s[:price]})",
      "says:  #{s[:says]}",
      "proof: #{s[:proof]}",
      "needs: #{need_line(all_steps(roads), s[:needs])}",
      "where: #{s[:where]}"
    ]
  end
  join_lines(
    append(
      body,
      reject((l) -> l.nil?, [unknown_line(steps)]),
      [operator_line(steps)]
    )
  )
end

@doc """
show_text: one step whole, with its state, why, and the steps that need it.
"""
def show_text(roads, s)
  steps = all_steps(roads)
  behind = map(
    (t) -> t[:key],
    filter((t) -> member?(s[:key], t[:needs]), steps)
  )
  owed = reject((k) -> member?(k, s[:needs]), s[:missing])
  extra = flat_map(
    %i[seen said assumed],
    fn(f)
      if get(s, f).nil?
        []
      else
        ["#{to_s(f)}: #{to_s(get(s, f))}"]
      end
    end
  )
  join_lines(
    append(
      [
        "#{mark(s[:state])} #{s[:key]}: #{state_word(s[:state])}",
        "says:  #{s[:says]}",
        "proof: #{s[:proof]}",
        "read:  #{verdict_word(s[:reading][:verdict])}: #{s[:reading][:why]}",
        "needs: #{need_line(steps, s[:needs])}",
        "where: #{s[:where]}",
        "price: #{s[:price]}",
        "by:    #{if s[:by] == ""
  "free"
else
  s[:by]
end}"
      ],
      extra,
      if is_empty(owed)
        []
      else
        ["owes:  #{need_line(steps, owed)}, before the last step"]
      end,
      ["needed by: #{need_line(steps, behind)}; opens #{to_s(s[:opens])}"]
    )
  )
end

@doc """
record_findings: what is wrong with a record as it is written: a field missing, a state typed in, a field no step has, a word where it proves nothing.

    record_findings({id: "x", says: "s", proof: "yes go", needs: [], done: true}) #=> ["`done` is typed, and a state is only read from the proof"]
"""
def record_findings(r)
  keys = map(first, map_entries(r))
  lost = filter((k) -> is_blank(to_s(get(r, k))), %i[id says proof])
  kind = proof_kind(to_s(r[:proof]))
  append(
    map((k) -> "it has no `#{to_s(k)}`", lost),
    if list?(r[:needs])
      []
    else
      ["`needs` is not a list"]
    end,
    map(
      (k) -> "`#{to_s(k)}` is typed, and a state is only read from the proof",
      filter((k) -> member?(k, TYPED), keys)
    ),
    map(
      (k) -> "`#{to_s(k)}` is no field of a step",
      reject((k) -> member?(k, FIELDS) or member?(k, TYPED), keys)
    ),
    flat_map(
      [[:seen, "look"], [:said, "yes"]],
      fn(p)
        text = get(r, first(p))
        if text.nil?
          []
        elsif kind != second(p)
          [
            "`#{to_s(first(p))}` proves nothing for a `#{kind}`: only its source does"
          ]
        elsif not dated?(to_s(text))
          ["`#{to_s(first(p))}` names no day"]
        else
          []
        end
      end
    )
  )
end

@doc """
step_findings: what is wrong with one weighed step.
"""
def step_findings(s, steps)
  problem = proof_problem(s[:proof])
  append(
    record_findings(s[:record]),
    map(
      (n) -> "it needs #{n}, which no road here has",
      filter((n) -> named(steps, n).nil?, s[:needs])
    ),
    if problem != nil and not is_blank(s[:proof])
      ["its proof is in no known form: #{problem}"]
    else
      []
    end,
    if s[:reading][:verdict] == :failed
      ["its proof can no longer hold: #{s[:reading][:why]}"]
    else
      []
    end,
    if s[:state] == :taken and not is_empty(s[:missing])
      [
        "taken by #{s[:by]} before its needs hold: #{need_line(steps, s[:missing])}"
      ]
    else
      []
    end,
    if s[:assumed].nil?
      []
    elsif is_blank(to_s(s[:assumed]))
      ["it is assumed without a reason"]
    elsif s[:state] == :assumed and member?(s[:key], ends(steps))
      ["it is assumed and no later step needs it paid"]
    else
      []
    end
  )
end

@doc """
twice: the values that stand more than once, each one time.

    twice(["a", "b", "a"]) #=> ["a"]
"""
def twice(xs)
  unique(filter((x) -> count_where((y) -> y == x, xs) > 1, xs))
end

@doc """
places: the entries of a step's `where`.

    places("shop: door.go, garden") #=> ["shop:door.go", "garden"]
"""
def places(where)
  reject(is_blank, map((p) -> replace(squish(p), ": ", ":"), split(where, ",")))
end

@doc """
crowded: the places where two steps in work may touch the same file. A repo with no file named stands for all its files.

    crowded([{key: "a", where: "shop"}, {key: "b", where: "shop:door.go"}]) #=> ["a, b are in work in the same place: shop"]
"""
def crowded(taken)
  all = unique(flat_map(taken, (s) -> places(s[:where])))
  repo = (p) -> before_first(p, ":")
  widest = reject((p) -> p != repo(p) and member?(repo(p), all), all)
  flat_map(
    widest,
    fn(p)
      here = filter(
        (s) -> any?((q) -> q == p or repo(q) == p, places(s[:where])),
        taken
      )
      if size(here) > 1
        [
          "#{join(map((s) -> s[:key], here), ", ")} are in work in the same place: #{p}"
        ]
      else
        []
      end
    end
  )
end

@doc """
loops_of: one path for each group of steps that wait for each other.

    loops_of(graph([["a", "b"], ["b", "a"], ["c", "a"]], {})) #=> [["a", "b"]]
"""
def loops_of(g)
  each_way = (k) -> filter((n) -> member?(k, reachable(g, n)), reachable(g, k))
  groups = unique(reject(is_empty, map(each_way, nodes(g))))
  map((group) -> cycle(subgraph(g, group)), groups)
end

@doc """
findings: every law the asked roads break, a line for each; [] when they hold.
"""
def findings(roads)
  steps = all_steps(roads)
  asked = asked_steps(roads)
  mine = (keys) -> any?((k) -> named(asked, k) != nil, keys)
  provable = reject(
    (s) -> member?(proof_kind(s[:proof]), %w[look yes]) or is_blank(s[:proof]),
    steps
  )
  shared = twice(map((s) -> squish(s[:proof]), provable))
  g = needs_graph(steps)
  loops = loops_of(g)
  append(
    flat_map(
      filter((r) -> r[:asked] and r[:called] != r[:name], roads),
      (r) -> ["#{r[:name]}: its first line calls it #{r[:called]}"]
    ),
    map((k) -> "#{k}: the id stands twice", twice(map((s) -> s[:key], asked))),
    flat_map(
      asked,
      (s) -> map((f) -> "#{s[:key]}: #{f}", step_findings(s, steps))
    ),
    map(
      (c) -> "#{cycle_text(c)}: these steps wait for each other",
      filter(mine, loops)
    ),
    flat_map(
      shared,
      fn(proof)
        keys = map(
          (s) -> s[:key],
          filter((s) -> squish(s[:proof]) == proof, provable)
        )
        if mine(keys)
          [
            "#{join(keys, ", ")}: one proof stands twice, need the step instead: #{proof}"
          ]
        else
          []
        end
      end
    ),
    crowded(filter((s) -> s[:state] == :taken, asked))
  )
end

@doc """
sized: the prices of steps added up as they are written, the sizes first; a step that costs nothing is left out.

    sized([{price: "S"}, {price: "9 coins"}, {price: "S"}]) #=> "2 x S + 9 coins"
    sized([]) #=> "nothing"
"""
def sized(steps)
  prices = reject(
    (p) -> is_blank(p) or p == "nothing",
    map((s) -> squish(s[:price]), steps)
  )
  kinds = unique(prices)
  sizes = filter((p) -> member?(p, %w[S M]), kinds)
  parts = map(
    fn(p)
      n = count_where((q) -> q == p, prices)
      if n > 1
        "#{to_s(n)} x #{p}"
      else
        p
      end
    end,
    append(sizes, reject((p) -> member?(p, sizes), kinds))
  )
  if is_empty(parts)
    "nothing"
  else
    join(parts, " + ")
  end
end

@doc """
table_cell: text safe in a cell of the page's tables, cut to a width.

    table_cell("a|b", 9) #=> "a\\|b"
"""
def table_cell(text, width)
  replace(truncate(squish(to_s(text)), width), "|", "\\|")
end

@doc """
box: a step's name in the diagram.

    box("tea:roof") #=> "tea_roof"
"""
def box(key)
  reduce((name, mark) -> replace(name, mark, "_"), key, %w[: -])
end

@doc """
diagram: the needs of a road as a mermaid drawing, a line for each step, coloured by state; a step of another road stands with that road's name.
"""
def diagram(road, steps)
  mine = road[:steps]
  foreign = filter(
    (s) -> s != nil and s[:road] != road[:name],
    map((k) -> named(steps, k), unique(flat_map(mine, (s) -> s[:needs])))
  )
  drawn = fn(s)
    label = if s[:road] == road[:name]
      s[:id]
    else
      s[:key]
    end
    "#{box(s[:key])}[\"#{label}\"]:::#{to_s(s[:state])}"
  end
  append(
    [
      "```mermaid",
      "flowchart LR",
      "  classDef done fill:#2e7d32,color:#fff",
      "  classDef assumed fill:#ef6c00,color:#fff",
      "  classDef taken fill:#1565c0,color:#fff",
      "  classDef ready fill:#a5d6a7,color:#000",
      "  classDef asks fill:#fdd835,color:#000"
    ],
    map((s) -> "  #{drawn(s)}", foreign),
    map(
      fn(s)
        if is_empty(s[:needs])
          "  #{drawn(s)}"
        else
          "  #{join(map(box, s[:needs]), " & ")} --> #{drawn(s)}"
        end
      end,
      mine
    ),
    ["```"]
  )
end

@doc """
page: the page of a road: title, diagram, a summary of five rows, and one table with each state as a symbol.
"""
def page(road, roads)
  steps = road[:steps]
  ready = in_state(steps, :ready)
  asks = in_state(steps, :asks)
  final = filter((s) -> member?(s[:key], ends(all_steps(roads))), steps)
  names = fn(xs)
    if is_empty(xs)
      "nothing"
    else
      join(map((s) -> s[:id], xs), ", ")
    end
  end
  closed = filter((s) -> s[:state] == :done, steps)
  left = reject((s) -> s[:state] == :done, steps)
  join_lines(
    append(
      [
        "# #{road[:name]}: #{road[:goal]}",
        "",
        "Rendered by `shinchoku road render #{road[:name]}.b`, never edited. #{road[:design]}",
        ""
      ],
      diagram(road, all_steps(roads)),
      [
        "",
        "| | |",
        "|---|---|",
        "| goal | #{table_cell(road[:goal], 120)} |",
        "| next | #{names(take(1, ready))} |",
        "| waits for the operator | #{names(asks)} |",
        "| spent; left | #{table_cell("#{sized(closed)}; #{sized(left)}", 160)} |",
        "| the end | #{names(final)} |",
        "",
        "#{join(map((st) -> "#{mark(st)} #{state_word(st)}", %i[done assumed taken ready asks waits unknown]), " · ")}",
        "",
        "| | step | says | by | price |",
        "|---|---|---|---|---|"
      ],
      map(
        fn(s)
          "| #{mark(s[:state])} | #{s[:id]} | #{table_cell(s[:says], 72)} | #{table_cell(s[:by], 20)} | #{table_cell(s[:price], 24)} |"
        end,
        steps
      ),
      [""]
    )
  )
end

@doc """
page_path: where the page of a road stands: beside it.

    page_path("/r/tea.b") #=> "/r/tea.md"
"""
def page_path(path)
  with_ending(path, ".md")
end

@doc """
with_ending: the file that stands beside a blue file under the same name with another ending.

    with_ending("/r/tea.b", ".lock") #=> "/r/tea.lock"
"""
def with_ending(path, ending)
  concat(strip_suffix(path, ".b"), ending)
end

@doc """
render: the page written beside its road, or with `check` compared with what stands there.
"""
def render(world, roads, check)
  road = first(roads)
  text = page(road, roads)
  path = page_path(road[:path])
  if check
    held = (world.file)(path)[:text]
    if held == text
      {status: 0, line: "fresh: #{path}"}
    else
      {
        status: 1,
        line: "stale: #{path}; write it: shinchoku road render #{road[:path]}"
      }
    end
  else
    (world.write)(path, text)
    {status: 0, line: "written: #{path}"}
  end
end

@doc """
show: the answer for one step by its id, or by `ROAD:ID` where two roads have the id.
"""
def show(roads, id)
  hits = filter((s) -> s[:key] == id or s[:id] == id, all_steps(roads))
  if is_empty(hits)
    {
      status: 1,
      err: "no step #{id} in #{join(map((r) -> r[:name], roads), ", ")}"
    }
  else
    {
      status: 0,
      line: join(map((s) -> show_text(roads, s), hits), unlines([""]))
    }
  end
end

@doc """
check: the answer of the laws: exit 1 and a line for each one broken.
"""
def check(roads)
  found = findings(roads)
  if is_empty(found)
    {status: 0, line: "✅ #{to_s(size(asked_steps(roads)))} steps hold the laws"}
  else
    {status: 1, line: join(map((f) -> "❌ #{f}", found), line_break)}
  end
end

@doc """
verb_line: the words each verb of the road takes, or nil for another verb.

    verb_line("walk") #=> nil
"""
def verb_line(verb)
  files = {name: :files, many: true, about: "a road, FILE.b"}
  get(
    {
      "next" => {
        name: "shinchoku road next",
        about: "the step to do now: ready, free, the one that opens most first",
        positional: [files]
      },
      "show" => {
        name: "shinchoku road show",
        about: "one step whole, with what needs it",
        positional: [{name: :id, about: "ID or ROAD:ID"}, files]
      },
      "check" => {
        name: "shinchoku road check",
        about: "a line for each law a road breaks, and exit 1",
        positional: [files]
      },
      "render" => {
        name: "shinchoku road render",
        about: "write the page of a road beside it",
        flags: {
          check: {default: false, about: "write nothing, refuse a stale page"}
        },
        positional: [{name: :file, about: "a road, FILE.b"}]
      }
    },
    verb
  )
end

def usage()
  join_lines(
    [
      "usage: shinchoku road next FILE...",
      "       shinchoku road show ID FILE...",
      "       shinchoku road check FILE...",
      "       shinchoku road render FILE [--check]"
    ]
  )
end

@doc """
answer: a verb's answer from the roads of its files.
"""
def answer(world, verb, opts)
  files = if verb == "render"
    [opts[:file]]
  else
    opts[:files]
  end
  roads = survey(world, load(world, files))
  if verb == "next"
    {status: 0, line: next_text(roads)}
  elsif verb == "show"
    show(roads, opts[:id])
  elsif verb == "check"
    check(roads)
  else
    render(world, roads, opts[:check])
  end
end

@doc """
door: `shinchoku road` with its words, answered as {status, line} or {status, err}; a road that cannot be read is exit 2.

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
        {status: 2, err: "shinchoku road #{verb}: #{squish(e.message)}"}
      end
    end
  end
end

@doc """
entry_text: one entry of a fixture as blue source: its id, what each entry of that fixture says, and the rest of this one.

    entry_text("warm", "says: 1", ", by: 2") #=> "{id: \"warm\", says: 1, by: 2}"
"""
def entry_text(id, said, rest)
  "{id: \"#{id}\", #{said}#{rest}}"
end

@doc """
list_text: a fixture as blue source: what the file says it is, then one definition that lists its entries.
"""
def list_text(about, name, entries)
  unlines(
    [
      "@moduledoc \"\"\"",
      about,
      "\"\"\"",
      "",
      "def #{name}()",
      "  [",
      join(entries, unlines([","])),
      "  ]",
      "end"
    ]
  )
end

def step_text(id, rest)
  entry_text(
    id,
    "says: \"#{id} stands\", where: \"#{id}\", price: \"S\", by: \"\", ",
    rest
  )
end

def road_text(name, steps)
  list_text("#{name}: a house for tea. Design: TEA.md", "steps", steps)
end

FOUND = [["grep", [says("origin/main:door_test.go")]]]

ABSENT = [["grep", [errs(1, "")]]]

@doc """
staged: a world whose roads are real files read by the real parser, and whose git and other sources answer from rows. The checkouts of `shop` stand under /code/a.
"""
def staged(roads, rows)
  dir = temp_dir("road")
  map((r) -> write_file(path_join(dir, first(r)), second(r)), roads)
  played = fake(
    append(
      rows,
      [
        ["ls -1 /code", [says(unlines(%w[a b]))]],
        ["symbolic-ref", [says("origin/main")]],
        ["log -1", [says("abc1234 of 2026-02-03")]]
      ]
    )
  )
  merge(
    played,
    {
      dir:,
      code: "/code",
      owners: [],
      file: shinchoku::genjou::read_host_file,
      there: (p) -> p == "/code/a/shop/.git" or path_exists(p),
      write: (p, text) -> write_file(p, text),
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

def on_road(world, args)
  door(
    world,
    map(
      fn(a)
        if ends_with?(a, ".b")
          path_join(world.dir, a)
        else
          a
        end
      end,
      args
    )
  )
end

@doc """
checked: what `check` says of one road with these steps.
"""
def checked(steps, rows)
  on_road(staged([["tea.b", road_text("tea", steps)]], rows), %w[check tea.b])
end

test "next: the free and ready step that opens most, with its needs and proof, and the operator's line last", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  w = staged(
    [
      [
        "tea.b",
        road_text(
          "tea",
          [
            step_text("lone", "proof: \"look it stands alone\", needs: []"),
            step_text("may", "proof: \"yes you may\", needs: []"),
            step_text(
              "plot",
              "proof: \"yes the plot\", needs: [], said: \"take it, 2026-02-01\""
            ),
            step_text("wall", "proof: \"look a wall\", needs: [\"plot\"]"),
            step_text(
              "roof",
              "proof: \"look a roof\", needs: [\"wall\", \"may\"]"
            ),
            step_text("guest", "proof: \"look a guest\", needs: [\"roof\"]")
          ]
        )
      ]
    ],
    []
  )
  o = on_road(w, %w[next tea.b])
  ls = split(o[:line], line_break)
  assert o[:status] == 0
  assert ls[0] == "🟢 tea:wall (opens 2, price S)"
  assert includes(ls[2], "look a wall")
  assert ls[3] == "needs: tea:plot ✅ done"
  assert last(ls) == "🟡 waits for the operator: tea:may (opens 2)"
  assert size(ls) <= 13
  assert not includes(o[:line], "guest")
end

test "next: a taken step is not offered, and with nothing free the count says why", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  taken = replace(
    step_text("wall", "proof: \"look a wall\", needs: []"),
    "by: \"\"",
    "by: \"ann\""
  )
  o = on_road(
    staged([["tea.b", road_text("tea", [taken])]], []),
    %w[next tea.b]
  )
  assert includes(o[:line], "no step is ready and free: 🔵 1")
end

test "a test is looked for on the default branch, and a source that does not answer is not known", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  proof = "test shop TestTheDoorOpens"
  w = staged([], ABSENT)
  assert read_test(staged([], FOUND), proof)[:verdict] == :done
  assert read_test(w, proof)[:verdict] == :pending
  assert includes(
    read_test(w, proof)[:why],
    "origin/main (abc1234 of 2026-02-03)"
  )
  broken = read_test(staged([], [["grep", [errs(128, "bad object")]]]), proof)
  assert broken[:verdict] == :unknown
  silent = read_test(
    staged([], [["symbolic-ref", [errs(128, "not a symbolic ref")]]]),
    proof
  )
  assert silent[:verdict] == :unknown
end

test "a repo without a checkout is not known, and one that two owners have is asked for by its owner", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  w = staged([], FOUND)
  gone = read_test(w, "test barn TestX")
  assert gone[:verdict] == :unknown
  assert includes(gone[:why], "no checkout of barn under /code")
  both = assoc(w, :there, (_p) -> true)
  assert includes(read_test(both, "test shop TestX")[:why], "OWNER/REPO")
  assert read_test(both, "test b/shop TestX")[:source] ==
    "git grep in /code/b/shop"
  assert read_test(assoc(both, :owners, %w[b a]), "test shop TestX")[:source] ==
    "git grep in /code/b/shop"
end

test "a step that is not known is never offered and opens nothing", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  w = staged(
    [
      [
        "tea.b",
        road_text(
          "tea",
          [
            step_text("wall", "proof: \"test barn TestWall\", needs: []"),
            step_text("roof", "proof: \"look a roof\", needs: [\"wall\"]")
          ]
        )
      ]
    ],
    []
  )
  o = on_road(w, %w[next tea.b])
  assert includes(o[:line], "no step is ready and free: ➖ 1 ❔ 1")
  assert includes(o[:line], "not known: tea:wall")
end

test "the real git: a test is found where it is declared, not in a list, a comment, a page or the branch at hand", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  root = temp_dir("code")
  repo = path_join(root, "a/shop")
  mkdir_p(repo)
  git = fn(args)
    exec_within(
      20000,
      "git",
      "-C",
      repo,
      "-c",
      "user.name=t",
      "-c",
      "user.email=t@t",
      "-c",
      "commit.gpgsign=false",
      "-c",
      "core.hooksPath=/dev/null",
      *args
    )
  end
  git(%w[init -q -b main])
  write_file(
    path_join(repo, "door_test.go"),
    unlines(
      [
        "// func TestOwed(t *testing.T) {",
        "owed := \"TestOwed\"",
        "func TestOpens(t *testing.T) {",
        "def test_it_shuts():"
      ]
    )
  )
  write_program(
    path_join(repo, "spec.b"),
    unlines(
      ["test \"the door is red\"", "  assert \"TestOwed\" != \"\"", "end"]
    )
  )
  write_file(
    path_join(repo, "notes.md"),
    unlines(["func TestOwed(t *testing.T) {"])
  )
  git(%w[add .])
  git(%w[commit -q -m one])
  git(%w[update-ref refs/remotes/origin/main HEAD])
  git(%w[symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main])
  write_file(
    path_join(repo, "new_test.go"),
    unlines(["func TestNew(t *testing.T) {"])
  )
  git(%w[add .])
  git(%w[commit -q -m two])
  w = merge(host, {code: root, owners: []})
  verdict = (name) -> read_test(w, "test shop #{name}")[:verdict]
  assert verdict("TestOpens") == :done
  assert verdict("test_it_shuts") == :done
  assert verdict("the door is red") == :done
  assert verdict("TestOwed") == :pending
  assert verdict("TestNew") == :pending
  assert verdict("TestOpen") == :pending
end

test "look holds only with what was seen, yes only with what was said, and both name the day", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  say = fn(proof, field, text)
    proof_reading({}, assoc({proof:}, field, text))[:verdict]
  end
  assert say("look a wall", :said, "2026-02-03") == :pending
  assert say("look a wall", :seen, "a wall") == :pending
  assert say("look a wall", :seen, "a wall, 2026-02-03") == :done
  assert say("yes go", :seen, "2026-02-03") == :pending
  assert say("yes go", :said, "go, 2026-02-03") == :done
end

test "one survey asks a source the same question one time"
  asked = cell(0)
  w = asked_once(
    {
      run: fn(_ms, argv)
        cell_put(asked, cell_get(asked) + 1)
        first(argv)
      end
    }
  )
  assert (w.run)(1, %w[a b]) == "a"
  assert (w.run)(1, %w[a b]) == "a"
  assert (w.run)(1, ["c"]) == "c"
  assert cell_get(asked) == 2
end

test "a target of state is read by its own reader", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  w = staged([], [["repos/a/shop/pulls/4", [doc({"merged" => true})]]])
  r = proof_reading(w, {proof: "merged:a/shop#4"})
  assert r[:verdict] != :pending
  assert includes(r[:source], "gh api")
end

test "check: a sound road holds the laws", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  o = checked(
    [
      step_text("wall", "proof: \"test shop TestWall\", needs: []"),
      step_text("roof", "proof: \"look a roof\", needs: [\"wall\"]")
    ],
    ABSENT
  )
  assert o == {status: 0, line: "✅ 2 steps hold the laws"}
end

test "check: an unknown need, a cycle, an id twice and a proof in no known form", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  o = checked(
    [
      step_text("wall", "proof: \"look a wall\", needs: [\"rof\"]"),
      step_text("a", "proof: \"look a\", needs: [\"b\"]"),
      step_text("b", "proof: \"look b\", needs: [\"a\"]"),
      step_text("self", "proof: \"look self\", needs: [\"self\"]"),
      step_text("c", "proof: \"look c\", needs: []"),
      step_text("c", "proof: \"done by ann\", needs: []"),
      step_text("d", "proof: \"on:shop@abc\", needs: []")
    ],
    []
  )
  assert o[:status] == 1
  assert includes(
    o[:line],
    "tea:wall: it needs tea:rof, which no road here has"
  )
  assert includes(o[:line], "tea:a -> tea:b -> tea:a: these steps wait")
  assert includes(o[:line], "tea:self -> tea:self: these steps wait")
  assert includes(o[:line], "tea:c: the id stands twice")
  assert includes(o[:line], "tea:c: its proof is in no known form")
  assert includes(o[:line], "tea:d: its proof is in no known form: on:shop@abc")
end

test "check: a state that is typed, a word where only the source proves, a field no step has", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  o = checked(
    [
      step_text("a", "proof: \"look a\", needs: [], done: true"),
      step_text(
        "b",
        "proof: \"test shop TestB\", needs: [], seen: \"2026-02-03\""
      ),
      step_text("c", "proof: \"look c\", needs: [], colour: \"red\""),
      step_text("d", "proof: \"yes d\", needs: [], said: \"sure\"")
    ],
    ABSENT
  )
  assert includes(o[:line], "tea:a: `done` is typed")
  assert includes(o[:line], "tea:b: `seen` proves nothing for a `test`")
  assert includes(o[:line], "tea:c: `colour` is no field")
  assert includes(o[:line], "tea:d: `said` names no day")
end

test "check: a step taken before its needs hold, and two steps in work in one place", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  by = (text) -> replace(text, "by: \"\"", "by: \"ann\"")
  o = checked(
    [
      by(step_text("wall", "proof: \"look a wall\", needs: []")),
      by(step_text("roof", "proof: \"look a roof\", needs: [\"wall\"]")),
      by(
        replace(
          step_text("door", "proof: \"look a door\", needs: []"),
          "where: \"door\"",
          "where: \"wall: door.go, yard\""
        )
      ),
      replace(
        step_text("gate", "proof: \"look a gate\", needs: []"),
        "where: \"gate\"",
        "where: \"wall\""
      )
    ],
    []
  )
  assert includes(
    o[:line],
    "tea:roof: taken by ann before its needs hold: tea:wall 🔵 in work"
  )
  assert includes(
    o[:line],
    "tea:wall, tea:door are in work in the same place: wall"
  )
  assert not includes(o[:line], "tea:gate")
  assert crowded(
    [{key: "a", where: "shop:x.go"}, {key: "b", where: "shop:y.go"}]
  ) == []
end

test "an assumed step lets the next one start and the last one not, and check wants its reason and its payer", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  tea = fn(reason)
    [
      step_text(
        "wall",
        "proof: \"look a wall\", needs: [], assumed: \"#{reason}\""
      ),
      step_text("roof", "proof: \"look a roof\", needs: [\"wall\"]"),
      step_text("guest", "proof: \"look a guest\", needs: [\"roof\"]")
    ]
  end
  w = staged([["tea.b", road_text("tea", tea("no rain yet"))]], [])
  assert includes(on_road(w, %w[next tea.b])[:line], "tea:roof")
  o = on_road(w, %w[show guest tea.b])
  assert includes(o[:line], "owes:  tea:wall ⚠️ assumed, before the last step")
  assert on_road(w, %w[check tea.b])[:status] == 0
  roofed = staged(
    [
      [
        "tea.b",
        replace(
          road_text("tea", tea("no rain yet")),
          "proof: \"look a roof\"",
          "seen: \"2026-02-03\", proof: \"look a roof\""
        )
      ]
    ],
    []
  )
  assert includes(on_road(roofed, %w[next tea.b])[:line], "no step is ready")
  assert includes(
    checked(tea(""), [])[:line],
    "tea:wall: it is assumed without a reason"
  )
  assert includes(
    checked(take(1, tea("no rain yet")), [])[:line],
    "tea:wall: it is assumed and no later step needs it paid"
  )
end

test "a need of another road is read from the file beside, and its steps are not offered", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  garden = [
    "garden.b",
    road_text(
      "garden",
      [step_text("path", "proof: \"test shop TestPath\", needs: []")]
    )
  ]
  tea = [
    "tea.b",
    road_text(
      "tea",
      [step_text("roof", "proof: \"look a roof\", needs: [\"garden:path\"]")]
    )
  ]
  open = staged([garden, tea], ABSENT)
  assert includes(on_road(open, %w[next tea.b])[:line], "no step is ready")
  held = staged([garden, tea], FOUND)
  assert includes(
    on_road(held, %w[next tea.b])[:line],
    "needs: garden:path ✅ done"
  )
  assert includes(
    on_road(held, %w[show garden:path tea.b])[:line],
    "needed by: tea:roof"
  )
  assert on_road(held, %w[check tea.b])[:status] == 0
  alone = staged([tea], ABSENT)
  assert includes(
    on_road(alone, %w[check tea.b])[:line],
    "it needs garden:path, which no road here has"
  )
end

test "check: one proof in two roads stands twice, and a road is called as its file", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  step = [step_text("path", "proof: \"test shop TestPath\", needs: []")]
  w = staged(
    [["garden.b", road_text("garden", step)], ["tea.b", road_text("te", step)]],
    ABSENT
  )
  o = on_road(w, %w[check garden.b tea.b])
  assert includes(o[:line], "garden:path, tea:path: one proof stands twice")
  assert includes(o[:line], "tea: its first line calls it te")
end

test "a road is data: a step that would have to be run, a missing file and no steps are refused", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  run_it = staged(
    [
      [
        "tea.b",
        unlines(["def steps()", "  [{id: read_file(\"/etc/hosts\")}]", "end"])
      ]
    ],
    []
  )
  o = on_road(run_it, %w[next tea.b])
  assert o[:status] == 2
  assert includes(o[:err], "this would have to be run: read_file")
  assert includes(
    on_road(run_it, %w[next none.b])[:err],
    "there is no such road"
  )
  bare = staged([["tea.b", unlines(["def other()", "  1", "end"])]], [])
  assert includes(on_road(bare, %w[check tea.b])[:err], "it defines no `steps`")
end

test "render: a page of twenty steps is one screen, and a stale page is refused", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  steps = map(
    fn(i)
      step_text(
        "s#{to_s(i)}",
        "proof: \"look s#{to_s(i)}\", needs: [#{if i == 0
  ""
else
  "\"s#{to_s(i - 1)}\""
end}]"
      )
    end,
    range(0, 20)
  )
  w = staged([["tea.b", road_text("tea", steps)]], [])
  assert on_road(w, %w[render tea.b --check])[:status] == 1
  assert on_road(w, %w[render tea.b])[:status] == 0
  assert on_road(w, %w[render tea.b --check])[:status] == 0
  text = read_file(path_join(w.dir, "tea.md"))
  assert size(split(text, line_break)) <= 70
  assert includes(text, "# tea: a house for tea")
  assert includes(text, "  tea_s0 --> tea_s1[\"s1\"]:::waits")
  assert includes(text, "| next | s0 |")
  assert includes(text, "| 🟢 | s0 | s0 stands |")
  assert includes(text, "| the end | s19 |")
  write_file(path_join(w.dir, "tea.md"), "#{text}x")
  o = on_road(w, %w[render tea.b --check])
  assert o[:status] == 1
  assert includes(o[:line], "stale")
end

test "the door refuses no verb, a wrong one and no file; an unknown step is said", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  w = staged(
    [
      [
        "tea.b",
        road_text("tea", [step_text("a", "proof: \"look a\", needs: []")])
      ]
    ],
    []
  )
  assert door(w, [])[:status] == 64
  assert door(w, ["walk"])[:status] == 64
  assert door(w, ["next"])[:status] == 64
  assert on_road(w, %w[show b tea.b]) == {status: 1, err: "no step b in tea"}
end

test "verb_line"
  assert verb_line("walk").nil?
end

test "with_ending"
  assert with_ending("/r/tea.b", ".lock") == "/r/tea.lock"
  assert with_ending("/r/tea", ".md") == "/r/tea.md"
end

test "entry_text"
  assert entry_text("warm", "says: 1", ", by: 2") ==
    "{id: \"warm\", says: 1, by: 2}"
end

test "list_text"
  assert list_text("tea: a house", "steps", %w[1 2]) ==
    unlines(
      [
        "@moduledoc \"\"\"",
        "tea: a house",
        "\"\"\"",
        "",
        "def steps()",
        "  [",
        "1,",
        "2",
        "  ]",
        "end"
      ]
    )
end

test "page_path"
  assert page_path("/r/tea.b") == "/r/tea.md"
end

test "box"
  assert box("tea:roof") == "tea_roof"
end

test "table_cell"
  assert table_cell("a|b", 9) == "a\\|b"
end

test "sized"
  assert sized(
    [{price: "S"}, {price: "M, two of them"}, {price: "S"}, {price: "9 coins"}]
  ) == "2 x S + M, two of them + 9 coins"
end

test "places"
  assert places("shop: door.go, garden") == %w[shop:door.go garden]
end

test "twice"
  assert twice(%w[a b a]) == ["a"]
end

test "record_findings"
  assert record_findings(
    {id: "x", says: "s", proof: "yes go", needs: [], done: true}
  ) == ["`done` is typed, and a state is only read from the proof"]
end

test "tally"
  assert tally([{state: :done}, {state: :done}]) == "✅ 2"
end

test "unknown_line"
  assert unknown_line([]).nil?
end

test "operator_line"
  assert operator_line([]) == "🟡 waits for the operator: nothing"
end

test "need_line"
  assert need_line([], []) == "nothing"
end

test "named"
  assert named([{key: "a:x"}], "a:y").nil?
end

test "in_state"
  assert get(
    in_state([{state: :ready, opens: 1}, {state: :ready, opens: 2}], :ready)[0],
    :opens
  ) == 2
end

test "asked_steps"
  assert asked_steps([{asked: true, steps: [1]}, {asked: false, steps: [2]}]) ==
    [1]
end

test "open_state"
  assert open_state({by: "", proof: "yes go"}, []) == :asks
end

test "holds?"
  assert holds?(:assumed) == true
end

test "own_state"
  assert own_state({}, {verdict: :unknown}) == :unknown
end

test "ends"
  assert ends([{key: "x", needs: []}]) == ["x"]
end

test "worded"
  assert worded(nil, "seen")[:verdict] == :pending
end

test "proof_problem"
  assert proof_problem("test shop TestTheDoorOpens").nil?
end

test "proof_kind"
  assert proof_kind("yes you may") == "yes"
end

test "dated?"
  assert dated?("seen on 2026-02-03, by two") == true
end

test "all_steps"
  assert all_steps([{steps: [1]}, {steps: [2]}]) == [1, 2]
end

test "named_roads"
  assert named_roads({name: "a", steps: [{needs: %w[a:x b:y]}]}) == ["b"]
end

test "step_of"
  assert step_of("tea", {id: "roof"})[:key] == "tea:roof"
end

test "full_need"
  assert full_need("tea", "roof") == "tea:roof"
end

test "heading"
  assert heading(
    join_lines(
      ["@moduledoc \"\"\"", "tea: a house for tea. Design: TEA.md", "\"\"\""]
    )
  ) == {called: "tea", goal: "a house for tea", design: "Design: TEA.md"}
end

test "name_of"
  assert name_of("/r/tea-house.b") == "tea-house"
end

test "chunked"
  assert chunked([1, 2, 3, 4]) == [[1, 2], [3, 4]]
end

test "value_of"
  assert value_of(first(read_forms("(list 1 \"a\")"))) == [1, "a"]
end

test "state_word"
  assert state_word(:taken) == "in work"
end

test "mark"
  assert mark(:done) == "✅"
end

test "loops_of"
  assert loops_of(graph([%w[a b], %w[b a], %w[c a]], {})) == [%w[a b]]
end

test "a source that stops answering half way is not known: the owners, the age of the branch, a broken world", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  proof = "test shop TestX"
  unlisted = read_test(
    staged([], [["ls -1", [errs(1, "Permission denied")]]]),
    proof
  )
  assert unlisted[:verdict] == :unknown
  ageless = read_test(
    staged([], append(ABSENT, [["log -1", [errs(128, "bad object")]]])),
    proof
  )
  assert ageless[:verdict] == :unknown
  patterned = read_test(
    staged(
      [],
      [
        ["-F -e", [says("origin/main:a.go")]],
        ["-E -e", [errs(128, "bad pattern")]]
      ]
    ),
    proof
  )
  assert patterned[:verdict] == :unknown
  assert proof_reading({}, {proof:})[:verdict] == :unknown
  assert proof_reading({}, {proof: "nonsense"})[:verdict] == :unknown
end

test "a proof by word needs words, and punctuation in a test's name matches itself"
  assert proof_problem("look") ==
    "`look` says in words what is looked at or agreed"
  assert proof_problem("yes") != nil
  assert includes(pattern("it's red"), "it.s red")
  assert heading(join_lines(["@moduledoc \"\"\"", "tea: a house", "\"\"\""])) ==
    {called: "tea", goal: "a house", design: ""}
  assert unknown_line(
    map((i) -> {key: "k#{to_s(i)}", state: :unknown, opens: 0}, range(0, 6))
  ) == "❔ not known: k0, k1, k2, k3 and 2 more (`show ID` says why)"
end

test "check: needs that are no list and a missing field are said, a proof that can no longer hold too", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  o = checked(
    [
      "{id: \"a\", proof: \"look a\", needs: \"b\"}",
      step_text("shut", "proof: \"merged:a/shop#4\", needs: []")
    ],
    [
      [
        "repos/a/shop/pulls/4",
        [
          doc(
            {
              "merged" => false,
              "state" => "closed",
              "head" => {"sha" => "0123"}
            }
          )
        ]
      ]
    ]
  )
  assert includes(o[:line], "tea:a: it has no `says`")
  assert includes(o[:line], "tea:a: `needs` is not a list")
  assert includes(o[:line], "tea:shut: its proof can no longer hold")
end

test "a page draws a step of another road under its road's name, and only what is asked is judged", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  twin = (id) -> step_text(id, "proof: \"test shop TestPath\", needs: []")
  w = staged(
    [
      ["garden.b", road_text("garden", [twin("path"), twin("track")])],
      [
        "tea.b",
        road_text(
          "tea",
          [
            step_text(
              "roof",
              "proof: \"look a roof\", needs: [\"garden:path\"], seen: \"whole, 2026-02-03\""
            ),
            replace(
              step_text("door", "proof: \"look a door\", needs: [\"lost\"]"),
              "by: \"\"",
              "by: \"ann\""
            )
          ]
        )
      ]
    ],
    ABSENT
  )
  on_road(w, %w[render tea.b])
  text = read_file(path_join(w.dir, "tea.md"))
  assert includes(text, "garden_path[\"garden:path\"]:::ready")
  assert not includes(on_road(w, %w[check tea.b])[:line], "stands twice")
  assert includes(
    on_road(w, %w[show roof tea.b])[:line],
    "seen: whole, 2026-02-03"
  )
  shown = on_road(w, %w[show door tea.b])[:line]
  assert includes(shown, "tea:lost ❌ no such step")
  assert includes(shown, "by:    ann")
end

test "a road that does not parse, steps that are no list, a name in place of a value and two files of one name are refused", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  bad = (text) -> on_road(staged([["tea.b", text]], []), %w[next tea.b])
  assert bad(unlines(["def steps("]))[:status] == 2
  assert includes(
    bad(unlines(["def steps()", "  \"a\"", "end"]))[:err],
    "not a list of records"
  )
  assert includes(
    bad(unlines(["def steps()", "  [{id: argv}]", "end"]))[:err],
    "this is a name"
  )
  w = staged([["tea.b", road_text("tea", [])]], [])
  mkdir_p(path_join(w.dir, "old"))
  write_program(path_join(w.dir, "old/tea.b"), road_text("tea", []))
  assert includes(
    on_road(w, %w[next tea.b old/tea.b])[:err],
    "two files are the road tea"
  )
  assert on_road(w, %w[next --help])[:status] == 0
  assert on_road(w, %w[next --walk tea.b])[:status] == 64
end
