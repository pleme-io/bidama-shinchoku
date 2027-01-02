@moduledoc """
rinen (理念) — why a project goes the way it goes: what it believes and the words it thinks in, each with its evidence, its dates and every version it ever had.

A philosophy is a blue file with a `@moduledoc` ("NAME: what it is about.
Where the long form is") and the definitions `beliefs` and `words`, or one of
them: lists of literal records. It is read as data and never run. A record is
never deleted and never silently rewritten: a new text moves the old one to
`was` with the day and the reason, a record that no longer stands gets `ended`.
The lock beside the file holds a digest for each version, so a change without
its history is refused. A promise of the spec or a step of a road names the
beliefs it `serves` as `NAME:ID`.

    version_of({was: [{says: "old"}]}) #=> 2
"""

use("gurafu", %i[cycle_text graph nodes reachable])
use("hikisuu", [:outcome])
use("hizuke", %i[days_between is_valid_date rfc3339_of_ms])
use("junjo", [:sort_stable_by])
use("kyohi", [:exit_status])

use(
  "moji",
  %i[after_first before_first includes is_blank is_digit lower squish]
)

use(
  "retsu",
  %i[count_where find_first first flat_map is_empty last reject second size]
)

use("ronri", [:every])
use("settei", [:merge])
use("shinchoku/genjou", %i[ask errs fake reading? says])

use(
  "shinchoku/road",
  %i[
    box
    entry_text
    heading
    loops_of
    name_of
    named
    page_path
    proof_kind
    proof_problem
    proof_reading
    table_cell
    twice
    value_of
    with_ending
  ]
)

use("shuugou", [:unique])

COMMON = %i[id says because since seen rests was ended]

FIELDS = {beliefs: %i[stands falls probe instead], words: %i[also apart held]}

NEEDED = %i[id says because since seen]

STANDS = %w[chosen measured read assumed]

HOW = %w[same replaced maybe none]

@doc """
mark: the symbol of what a belief stands on, or of a record that ended.

    mark("measured") #=> "🟢"
    mark("assumed") #=> "⚠️"
"""
def mark(stands)
  get(
    {
      "chosen" => "🧭",
      "measured" => "🟢",
      "read" => "📖",
      "assumed" => "⚠️",
      "ended" => "➖"
    },
    stands
  ) or "❔"
end

@doc """
mark_word: what a belief stands on, in words.

    mark_word("read") #=> "read in a source"
"""
def mark_word(stands)
  get(
    {
      "chosen" => "chosen by us",
      "measured" => "measured by us",
      "read" => "read in a source",
      "assumed" => "assumed, not shown yet"
    },
    stands
  ) or to_s(stands)
end

@doc """
day: a day written as year, month and day, as three numbers, or nil when it is no day.

    day("2026-02-03") #=> [2026, 2, 3]
    day("2026-02-31") #=> nil
"""
def day(text)
  parts = split(to_s(text), "-")
  if size(parts) == 3 and
      map(moji::size, parts) == [4, 2, 2] and
      every(is_digit, parts) and
      is_valid_date(*map(to_int, parts))
    map(to_int, parts)
  end
end

@doc """
days_since: how many days lie between two written days.

    days_since("2026-02-03", "2026-02-10") #=> 7
"""
def days_since(from, to)
  days_between(*append(day(from), day(to)))
end

@doc """
earlier?: whether a written day lies before another.

    earlier?("2026-02-03", "2026-02-10") #=> true
    earlier?("2026-02-03", "2026-02-03") #=> false
"""
def earlier?(one, other)
  days_since(one, other) > 0
end

@doc """
records_in: the records a definition of the file lists, or none when the file does not define it; raises when it is no list of literal records.
"""
def records_in(forms, name)
  form = find_first(
    fn(f)
      list?(f) and
        size(f) == 3 and
        list?(second(f)) and
        to_s(first(second(f))) == name
    end,
    forms
  )
  if form.nil?
    []
  else
    records = value_of(last(form))
    if not list?(records) or not every(map?, records)
      raise(:parse_error, "`#{name}` is not a list of records")
    end
    records
  end
end

@doc """
entry: a record as the philosophy knows it: its kind, its key, and the record as it was written.

    entry("tea", :words, {id: "cup"})[:key] #=> "tea:cup"
"""
def entry(name, kind, record)
  merge(
    {
      says: "",
      because: "",
      stands: "",
      falls: "",
      probe: "",
      held: "",
      apart: ""
    },
    merge(
      record,
      {
        kind:,
        name:,
        key: "#{name}:#{to_s(record[:id])}",
        rests: map(
          fn(r)
            if includes(to_s(r), ":")
              to_s(r)
            else
              "#{name}:#{to_s(r)}"
            end
          end,
          listed(record, :rests)
        ),
        was: listed(record, :was),
        also: listed(record, :also),
        instead: listed(record, :instead),
        record:
      }
    )
  )
end

@doc """
listed: a field that holds a list, empty when it is absent or no list.

    listed({a: [1]}, :a) #=> [1]
    listed({a: 1}, :a) #=> []
"""
def listed(record, field)
  held = get(record, field)
  if list?(held)
    held
  else
    []
  end
end

@doc """
version_of: the version of a record: one, and one more for each text it had before.

    version_of({was: []}) #=> 1
"""
def version_of(e)
  1 + size(e[:was])
end

@doc """
texts_of: every text a record ever had, the oldest first and the present one last.

    texts_of({says: "new", was: [{says: "old"}]}) #=> ["old", "new"]
"""
def texts_of(e)
  append(map((w) -> to_s(w[:says]), e[:was]), [to_s(e[:says])])
end

@doc """
print_of: the digest of a text, blind to how its blanks are set.

    print_of("a  b") == print_of("a b") #=> true
"""
def print_of(text)
  join(take(16, chars(blake3_hex(squish(text)))), "")
end

@doc """
lock_lines: the lock of a philosophy: for each version of each record its key, number and digest.
"""
def lock_lines(entries)
  flat_map(
    entries,
    fn(e)
      numbered(
        (text, n) -> join([to_s(e[:id]), to_s(n), print_of(text)], "\t"),
        texts_of(e)
      )
    end
  )
end

@doc """
numbered: a list walked with the number of each item, from one.

    numbered((x, n) -> [n, x], ["a", "b"]) #=> [[1, "a"], [2, "b"]]
"""
def numbered(f, xs)
  reduce((acc, x) -> append(acc, [f(x, size(acc) + 1)]), [], xs)
end

@doc """
philosophy_of: a philosophy from its file, its text and its text after type erasure; raises when it holds neither beliefs nor words.
"""
def philosophy_of(path, text, erased)
  name = name_of(path)
  forms = read_forms(erased)
  entries = flat_map(
    %i[beliefs words],
    (kind) -> map((r) -> entry(name, kind, r), records_in(forms, to_s(kind)))
  )
  if is_empty(entries)
    raise(:parse_error, "it defines no `beliefs` and no `words`")
  end
  merge(heading(text), {name:, path:, entries:})
end

@doc """
lock_path: where the lock of a philosophy stands: beside it.

    lock_path("/r/tea.b") #=> "/r/tea.lock"
"""
def lock_path(path)
  with_ending(path, ".lock")
end

@doc """
host: the world of this machine: the road's, with the day, where it stands, the names in a directory, the files under it and whether a checkout is the first one of its repo.
"""
def host()
  merge(
    shinchoku::road::host,
    {
      today: take_day(rfc3339_of_ms(now_ms)),
      here: cwd,
      names: (dir) -> sort_stable_by((n) -> n, ls(dir)),
      main: (dir) -> is_dir?(path_join(dir, ".git")),
      tree: fn(dir)
        if is_dir?(dir)
          walk_dir(dir)
        else
          []
        end
      end
    }
  )
end

@doc """
take_day: the day of a moment.

    take_day("2026-02-03T04:05:06Z") #=> "2026-02-03"
"""
def take_day(moment)
  before_first(moment, "T")
end

@doc """
erased_forms: the forms of a blue file after type erasure; raises with the file's name when blue cannot read it.
"""
def erased_forms(world, path)
  erased = ask(world, [self_exe, "erase", path], "blue erase")
  if reading?(erased)
    raise(:parse_error, "#{path}: #{erased[:why]}")
  end
  erased
end

@doc """
philosophy_at: the philosophy in a file, with its lock as it stands; raises with the file's name when it cannot be read.
"""
def philosophy_at(world, path)
  held = (world.file)(path)
  if held[:text].nil?
    raise(:not_found, "#{path}: #{held[:why] or "there is no such philosophy"}")
  end
  erased = erased_forms(world, path)
  begin
    merge(
      philosophy_of(path, held[:text], erased),
      {
        lock: (world.file)(lock_path(path))[:text],
        page: (world.file)(page_path(path))[:text]
      }
    )
  rescue e
    raise(:parse_error, "#{path}: #{squish(e.message)}")
  end
end

@doc """
load: the philosophies of the files; raises when two files have one name.
"""
def load(world, files)
  all = map((f) -> philosophy_at(world, f), unique(files))
  names = twice(map((p) -> p[:name], all))
  if not is_empty(names)
    raise(:invalid, "two files are the philosophy #{first(names)}")
  end
  all
end

@doc """
entries_of: every record of the philosophies.

    entries_of([{entries: [1]}, {entries: [2]}]) #=> [1, 2]
"""
def entries_of(all)
  flat_map(all, (p) -> p[:entries])
end

@doc """
ended?: whether a record no longer stands.

    ended?({ended: {on: "2026-02-03"}}) #=> true
"""
def ended?(e)
  map?(e[:ended])
end

@doc """
successor: the key of the record that took the place of one that ended, or nil.

    successor({name: "tea", ended: {now: "cup"}}) #=> "tea:cup"
"""
def successor(e)
  now = to_s(e[:ended][:now] or "")
  if is_blank(now)
    nil
  elsif includes(now, ":")
    now
  else
    "#{e[:name]}:#{now}"
  end
end

@doc """
shape_findings: what is wrong with a record as it is written.
"""
def shape_findings(e)
  r = e[:record]
  keys = map(first, map_entries(r))
  allowed = append(COMMON, get(FIELDS, e[:kind]))
  wanted = if e[:kind] == :beliefs
    append(NEEDED, [:stands])
  else
    NEEDED
  end
  append(
    map(
      (k) -> "it has no `#{to_s(k)}`",
      filter((k) -> is_blank(to_s(get(r, k))), wanted)
    ),
    map(
      fn(k)
        if k == :version
          "`version` is typed, and it is counted from `was`"
        else
          "`#{to_s(k)}` is no field of #{if e[:kind] == :beliefs
  "a belief"
else
  "a word"
end}"
        end
      end,
      reject((k) -> member?(k, allowed), keys)
    ),
    map(
      (k) -> "`#{to_s(k)}` is not a list",
      filter(
        (k) -> get(r, k) != nil and not list?(get(r, k)),
        %i[rests was also instead]
      )
    ),
    if e[:kind] == :beliefs and
        not is_blank(e[:stands]) and
        not member?(e[:stands], STANDS)
      [
        "it stands on `#{e[:stands]}`, and that is none of #{join(STANDS, ", ")}"
      ]
    else
      []
    end,
    if member?(e[:stands], %w[measured read assumed]) and is_blank(e[:falls])
      ["it has no `falls`: what would show that it is wrong"]
    else
      []
    end,
    instead_findings(e),
    probe_findings(e)
  )
end

@doc """
instead_findings: a way that was turned down without saying which one or why.

    instead_findings({instead: [{what: "a pot", why: "it cools"}]}) #=> []
    instead_findings({instead: ["a pot"]}) #=> ["`instead` holds records of `what` was turned down and `why`"]
"""
def instead_findings(e)
  whole = fn(w)
    map?(w) and every((k) -> not is_blank(to_s(get(w, k))), %i[what why])
  end
  if every(whole, e[:instead])
    []
  else
    ["`instead` holds records of `what` was turned down and `why`"]
  end
end

@doc """
probe_findings: why a probe cannot be read: nothing says what it looks for, it has no known form, or it asks for a person's word.

    probe_findings({probe: "", falls: ""}) #=> []
    size(probe_findings({probe: "look it is warm", falls: "it is cold"})) #=> 1
"""
def probe_findings(e)
  if is_blank(to_s(e[:probe]))
    []
  elsif is_blank(to_s(e[:falls]))
    ["it has a `probe` and no `falls` to say what the probe looks for"]
  elsif member?(proof_kind(e[:probe]), %w[look yes])
    ["`probe` asks a source, `test REPO NAME` or a target; no person's word"]
  else
    problem = proof_problem(e[:probe])
    if problem.nil?
      []
    else
      ["`probe`: #{problem}"]
    end
  end
end

@doc """
day_findings: the days of a record that are no days, or stand in the wrong order.
"""
def day_findings(e)
  rows = append(
    [["since", e[:since]]],
    map((w) -> ["until", w[:until]], e[:was]),
    [["seen", e[:seen]]]
  )
  given = reject((r) -> is_blank(to_s(second(r))), rows)
  wrong = filter((r) -> day(second(r)).nil?, given)
  if not is_empty(wrong)
    map((r) -> "`#{first(r)}` is no day: #{to_s(second(r))}", wrong)
  else
    flat_map(
      numbered((r, n) -> [r, n], given),
      fn(p)
        before = if second(p) > 1
          given[second(p) - 2]
        end
        here = first(p)
        if before != nil and earlier?(second(here), second(before))
          [
            "`#{first(here)}` #{second(here)} lies before `#{first(before)}` #{second(before)}"
          ]
        else
          []
        end
      end
    )
  end
end

@doc """
history_findings: what an old text or an end leaves unsaid.
"""
def history_findings(e, entries)
  append(
    flat_map(
      e[:was],
      fn(w)
        map(
          (k) -> "an old text has no `#{to_s(k)}`",
          filter((k) -> is_blank(to_s(get(w, k))), %i[says until why])
        )
      end
    ),
    if ended?(e)
      end_findings(e, entries)
    elsif e[:ended] != nil
      ["`ended` is no record of `on`, `why`, `how` and `now`"]
    else
      []
    end
  )
end

@doc """
end_findings: what is wrong with the end of a record: no day, no reason, an unknown way, or a successor that is not there or ended too.
"""
def end_findings(e, entries)
  end_ = e[:ended]
  next_ = successor(e)
  heir = if next_ != nil
    named(entries, next_)
  end
  append(
    if day(end_[:on]).nil?
      ["it ended on no day"]
    elsif day(e[:since]) != nil and earlier?(end_[:on], e[:since])
      ["it ended before it began"]
    else
      []
    end,
    if is_blank(to_s(end_[:why] or ""))
      ["it ended without a reason"]
    else
      []
    end,
    if not member?(end_[:how], HOW)
      ["`how` it ended is none of #{join(HOW, ", ")}"]
    elsif end_[:how] == "none" and next_ != nil
      ["nothing took its place, and `now` names #{next_}"]
    elsif end_[:how] != "none" and next_.nil?
      ["`now` does not say what took its place"]
    elsif next_ != nil and heir.nil?
      ["#{next_} took its place, and no file here has it"]
    elsif heir != nil and ended?(heir)
      ["#{next_} took its place, and that ended too"]
    else
      []
    end
  )
end

@doc """
rest_findings: what a record that stands rests on and may not: a thing nobody wrote down, or one that ended.
"""
def rest_findings(e, entries)
  if ended?(e)
    []
  else
    flat_map(
      e[:rests],
      fn(key)
        below = named(entries, key)
        if below.nil?
          ["it rests on #{key}, which no file here has"]
        elsif ended?(below)
          ["it rests on #{key}, which ended#{heir_text(below)}"]
        else
          []
        end
      end
    )
  end
end

@doc """
heir_text: the words that name what took a record's place, empty when nothing did.

    heir_text({name: "a", ended: {now: "y"}}) #=> "; a:y took its place"
    heir_text({name: "a", ended: {}}) #=> ""
"""
def heir_text(e)
  heir = successor(e)
  if heir.nil?
    ""
  else
    "; #{heir} took its place"
  end
end

@doc """
calls: every name a standing word answers to, folded.

    calls({id: "Cup", also: ["mug"]}) #=> ["cup", "mug"]
"""
def calls(e)
  unique(map((n) -> lower(squish(to_s(n))), append([e[:id]], e[:also])))
end

@doc """
clash_findings: the names that two standing words answer to, and the ids that stand twice.
"""
def clash_findings(entries)
  living = filter((e) -> e[:kind] == :words and not ended?(e), entries)
  names = twice(flat_map(living, calls))
  append(
    map((k) -> "❌ #{k}: it stands twice", twice(map((e) -> e[:key], entries))),
    map(
      fn(n)
        owners = filter((e) -> member?(n, calls(e)), living)
        "❌ #{n}: #{to_s(size(owners))} words answer to it: #{join(map((e) -> e[:key], owners), ", ")}"
      end,
      filter(
        fn(n)
          size(
            unique(
              map((e) -> e[:key], filter((e) -> member?(n, calls(e)), living))
            )
          ) > 1
        end,
        names
      )
    )
  )
end

@doc """
ring_findings: the records that rest on each other in a ring.
"""
def ring_findings(entries)
  map(
    (ring) -> "❌ they rest on each other: #{cycle_text(ring)}",
    loops_of(
      graph(flat_map(entries, (e) -> map((r) -> [e[:key], r], e[:rests])), {})
    )
  )
end

@doc """
lock_findings: where the history of a philosophy was rewritten: a version whose digest moved, one that is gone, one that nobody locked.
"""
def lock_findings(p)
  kept = reject(is_blank, split(p[:lock] or "", line_break))
  now = lock_lines(p[:entries])
  head = (l) -> join(take(2, split(l, "\t")), "\t")
  heads = map(head, now)
  spoken = fn(l)
    parts = split(l, "\t")
    "#{p[:name]}:#{parts[0]} version #{parts[1]}"
  end
  render = "shinchoku why render #{p[:path]}"
  append(
    map(
      fn(l)
        if member?(head(l), heads)
          "❌ #{spoken(l)}: its text changed and its history does not say so; move the old text to `was` with the day and the reason"
        else
          "❌ #{spoken(l)}: it is gone; a record ends with `ended`, it is never deleted"
        end
      end,
      reject((l) -> member?(l, now), kept)
    ),
    map(
      (l) -> "❌ #{spoken(l)}: it is not in the lock yet; write it: #{render}",
      filter((l) -> not member?(head(l), map(head, kept)), now)
    )
  )
end

@doc """
findings: every law a list of philosophies breaks, one sentence each.
"""
def findings(all, served)
  entries = entries_of(all)
  append(
    flat_map(
      entries,
      fn(e)
        map(
          (f) -> "❌ #{e[:key]}: #{f}",
          append(
            shape_findings(e),
            day_findings(e),
            history_findings(e, entries),
            rest_findings(e, entries)
          )
        )
      end
    ),
    clash_findings(entries),
    ring_findings(entries),
    flat_map(all, lock_findings),
    served_findings(served, entries, map((p) -> p[:name], all))
  )
end

@doc """
served_findings: what a promise or a step serves and may not: a belief of these files that is not there, or one that ended.
"""
def served_findings(served, entries, names)
  flat_map(
    filter((s) -> member?(before_first(s[:key], ":"), names), served),
    fn(s)
      e = named(entries, s[:key])
      if e.nil?
        ["❌ #{s[:by]} serves #{s[:key]}, which no file here has"]
      elsif ended?(e)
        ["❌ #{s[:by]} serves #{s[:key]}, which ended#{heir_text(e)}"]
      else
        []
      end
    end
  )
end

@doc """
served_in: who serves what in the forms of a file: each record with a `serves` and a name.

    served_in(first(read_forms("(hash-map :id \"a\" :serves (list \"t:x\"))"))) #=> [{by: "a", key: "t:x"}]
"""
def served_in(form)
  if not list?(form) or is_empty(form)
    []
  else
    here = if to_s(first(form)) == "hash-map"
      pairs = retsu::chunk(retsu::rest(form), 2)
      held = fn(k)
        hit = find_first((p) -> to_s(first(p)) == k, pairs)
        if hit != nil
          second(hit)
        end
      end
      map(
        (key) -> {by: to_s(held("id") or held("name") or "a record"), key:},
        filter(string?, flat_strings(held("serves")))
      )
    else
      []
    end
    append(here, flat_map(retsu::rest(form), served_in))
  end
end

@doc """
flat_strings: a text as a list of one, a list form as its members.

    flat_strings("a") #=> ["a"]
"""
def flat_strings(form)
  if string?(form)
    [form]
  elsif list?(form) and not is_empty(form)
    retsu::rest(form)
  else
    []
  end
end

@doc """
served_by: every promise, debt, step and case of the project around the files that serves a belief, each with its file.
"""
def served_by(world, all)
  roots = unique(map((p) -> path_dirname(path_dirname(p[:path])), all))
  files = flat_map(
    roots,
    fn(root)
      flat_map(
        %w[spec roadmap cases],
        fn(d)
          filter((f) -> ends_with?(f, ".b"), (world.tree)(path_join(root, d)))
        end
      )
    end
  )
  flat_map(
    sort_stable_by((f) -> f, unique(files)),
    fn(f)
      if includes((world.file)(f)[:text] or "", "serves:")
        map(
          fn(s)
            assoc(
              s,
              :by,
              "#{path_basename(path_dirname(f))}/#{path_basename(f)} #{s[:by]}"
            )
          end,
          flat_map(read_forms(erased_forms(world, f)), served_in)
        )
      else
        []
      end
    end
  )
end

@doc """
events: how the records came to be what they are: new, changed and ended, each with its day, the oldest first.

    map((e) -> e[:what], events([{key: "a:x", says: "s", since: "2026-02-03", was: []}])) #=> ["new"]
"""
def events(entries)
  sort_stable_by(
    (v) -> v[:on],
    flat_map(
      entries,
      fn(e)
        texts = texts_of(e)
        append(
          [
            {on: to_s(e[:since]), what: "new", key: e[:key], text: first(texts)}
          ],
          numbered(
            fn(w, n)
              {
                on: to_s(w[:until]),
                what: "changed",
                key: e[:key],
                text: "#{texts[n]} (#{to_s(w[:why])})"
              }
            end,
            e[:was]
          ),
          if ended?(e)
            [
              {
                on: to_s(e[:ended][:on]),
                what: "ended",
                key: e[:key],
                text: "#{to_s(e[:ended][:why])}#{heir_text(e)}"
              }
            ]
          else
            []
          end
        )
      end
    )
  )
end

@doc """
event_mark: the symbol of an event.

    event_mark("new") #=> "➕"
"""
def event_mark(what)
  get({"new" => "➕", "changed" => "✏️", "ended" => "➖"}, what) or "❔"
end

@doc """
drawing: what rests on what, as a mermaid drawing coloured by what each belief stands on.
"""
def drawing(standing)
  tied = filter(
    fn(e)
      not is_empty(e[:rests]) or
        any?((o) -> member?(e[:key], o[:rests]), standing)
    end,
    standing
  )
  if is_empty(tied)
    []
  else
    here = map((e) -> e[:name], take(1, standing))
    label = fn(key)
      if member?(before_first(key, ":"), here)
        after_first(key, ":")
      else
        key
      end
    end
    append(
      [
        "```mermaid",
        "flowchart LR",
        "  classDef chosen fill:#1565c0,color:#fff",
        "  classDef measured fill:#2e7d32,color:#fff",
        "  classDef read fill:#a5d6a7,color:#000",
        "  classDef assumed fill:#ef6c00,color:#fff",
        "  classDef word fill:#eceff1,color:#000"
      ],
      map(
        fn(e)
          "  #{box(e[:key])}[\"#{label(e[:key])}\"]:::#{if is_blank(e[:stands])
  "word"
else
  e[:stands]
end}"
        end,
        tied
      ),
      flat_map(
        tied,
        fn(e)
          map(
            (r) -> "  #{box(r)}[\"#{label(r)}\"] --> #{box(e[:key])}",
            e[:rests]
          )
        end
      ),
      ["```", ""]
    )
  end
end

@doc """
dates: the version and the days of a record, short.

    dates({since: "2026-02-03", seen: "2026-02-10", was: []}) #=> "v1 · 2026-02-03 · seen 2026-02-10"
"""
def dates(e)
  "v#{to_s(version_of(e))} · #{to_s(e[:since])} · seen #{to_s(e[:seen])}"
end

@doc """
probed: the standing beliefs that say where they can be asked.

    probed([{probe: ""}]) #=> []
"""
def probed(entries)
  reject((e) -> is_blank(to_s(e[:probe])) or ended?(e), entries)
end

@doc """
turned_down: the part of the page with the ways that were not taken, none when no belief names one.

    turned_down([{id: "a", instead: []}]) #=> []
"""
def turned_down(beliefs)
  rows = flat_map(
    beliefs,
    fn(e)
      map(
        fn(w)
          "| #{table_cell(w[:what], 120)} | #{table_cell(w[:why], 200)} | #{to_s(e[:id])} |"
        end,
        e[:instead]
      )
    end
  )
  if is_empty(rows)
    []
  else
    append(
      [
        "## What we turned down",
        "",
        "| not this | because | we chose |",
        "|---|---|---|"
      ],
      rows,
      [""]
    )
  end
end

@doc """
page: the page of a philosophy: a drawing, the beliefs, the words, how they changed and what ended.
"""
def page(p)
  standing = reject(ended?, p[:entries])
  beliefs = filter((e) -> e[:kind] == :beliefs, standing)
  held = filter((e) -> e[:kind] == :words, standing)
  over = filter(ended?, p[:entries])
  said = reverse(events(p[:entries]))
  file = path_basename(p[:path])
  join_lines(
    append(
      [
        "# #{p[:name]}: #{p[:goal]}",
        "",
        "Rendered by `shinchoku why render #{file}`, never edited. #{p[:design]}",
        ""
      ],
      drawing(standing),
      if is_empty(beliefs)
        []
      else
        append(
          [
            "## What we believe",
            "",
            join(
              append(
                map((s) -> "#{mark(s)} #{mark_word(s)}", STANDS),
                if is_empty(probed(beliefs))
                  []
                else
                  ["🔎 asked at its source"]
                end
              ),
              " · "
            ),
            "",
            "| | belief | says | because | falls when | |",
            "|---|---|---|---|---|---|"
          ],
          map(
            fn(e)
              "| #{mark(e[:stands])} | **#{to_s(e[:id])}** | #{table_cell(e[:says], 200)} | #{table_cell(e[:because], 220)} | #{if is_empty(probed([e]))
  ""
else
  "🔎 "
end}#{table_cell(e[:falls], 140)} | #{dates(e)} |"
            end,
            beliefs
          ),
          [""]
        )
      end,
      turned_down(beliefs),
      if is_empty(held)
        []
      else
        append(
          [
            "## The words",
            "",
            "| word | means | not to be taken for | held by | also called | |",
            "|---|---|---|---|---|---|"
          ],
          map(
            fn(e)
              "| **#{to_s(e[:id])}** | #{table_cell(e[:says], 200)} | #{table_cell(e[:apart], 140)} | #{table_cell(e[:held], 80)} | #{table_cell(join(map(to_s, e[:also]), ", "), 80)} | #{dates(e)} |"
            end,
            held
          ),
          [""]
        )
      end,
      [
        "## How it changed",
        "",
        "| | day | what | now says |",
        "|---|---|---|---|"
      ],
      map(
        fn(v)
          "| #{event_mark(v[:what])} | #{v[:on]} | #{after_first(v[:key], ":")} | #{table_cell(v[:text], 120)} |"
        end,
        take(12, said)
      ),
      if size(said) > 12
        ["", "#{to_s(size(said) - 12)} older: `shinchoku why changed #{file}`."]
      else
        []
      end,
      if is_empty(over)
        []
      else
        append(
          [
            "",
            "## What ended",
            "",
            "| | was | why | now |",
            "|---|---|---|---|"
          ],
          map(
            fn(e)
              "| ➖ | #{to_s(e[:id])}: #{table_cell(e[:says], 120)} | #{table_cell(to_s(e[:ended][:why]), 140)} | #{successor(e) or "nothing"} |"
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
render: the page and the lock written beside the philosophy, or with `check` compared with what stands there. A lock that a rewritten history breaks is never written again.
"""
def render(world, p, check)
  text = page(p)
  lock = unlines(lock_lines(p[:entries]))
  broken = filter(
    (f) -> includes(f, "its text changed") or includes(f, "it is gone"),
    lock_findings(p)
  )
  if not is_empty(broken)
    {status: 1, line: join(broken, line_break)}
  elsif check
    if p[:page] == text and p[:lock] == lock
      {status: 0, line: "fresh: #{page_path(p[:path])}"}
    else
      {
        status: 1,
        line: "stale: #{page_path(p[:path])}; write it: shinchoku why render #{p[:path]}"
      }
    end
  else
    (world.write)(page_path(p[:path]), text)
    (world.write)(lock_path(p[:path]), lock)
    {
      status: 0,
      line: "written: #{page_path(p[:path])} and #{lock_path(p[:path])}"
    }
  end
end

@doc """
check: the answer of the laws: exit 1 and a line for each one broken, a stale page among them.
"""
def check(world, all)
  found = findings(all, served_by(world, all))
  stale = if is_empty(found)
    map(
      (r) -> "❌ #{r[:line]}",
      filter((r) -> r[:status] != 0, map((p) -> render(world, p, true), all))
    )
  else
    []
  end
  lines = append(found, stale)
  if is_empty(lines)
    entries = entries_of(all)
    {
      status: 0,
      line: "✅ #{to_s(count_where((e) -> e[:kind] == :beliefs, entries))} beliefs and #{to_s(count_where((e) -> e[:kind] == :words, entries))} words hold the laws"
    }
  else
    {status: 1, line: join(lines, line_break)}
  end
end

@doc """
show: one record whole, with its history, what rests on it and what serves it.
"""
def show(world, all, id)
  entries = entries_of(all)
  hits = filter((e) -> e[:key] == id or to_s(e[:id]) == id, entries)
  if is_empty(hits)
    {
      status: 1,
      err: "no belief or word #{id} in #{join(map((p) -> p[:name], all), ", ")}"
    }
  else
    served = served_by(world, all)
    {
      status: 0,
      line: join(map((e) -> show_text(e, entries, served), hits), unlines([""]))
    }
  end
end

@doc """
show_text: the lines of `show` for one record.
"""
def show_text(e, entries, served)
  rows = [
    ["because", e[:because]],
    [
      "stands on",
      if is_blank(e[:stands])
        ""
      else
        mark_word(e[:stands])
      end
    ],
    ["falls when", e[:falls]],
    ["asked at", e[:probe]],
    [
      "instead of",
      join(
        map((w) -> "#{to_s(w[:what])} (#{to_s(w[:why])})", e[:instead]),
        "; "
      )
    ],
    ["not", e[:apart]],
    ["held by", e[:held]],
    ["also", join(map(to_s, e[:also]), ", ")],
    ["rests on", join(e[:rests], ", ")],
    [
      "carries",
      join(
        map(
          (o) -> o[:key],
          filter((o) -> member?(e[:key], o[:rests]), entries)
        ),
        ", "
      )
    ],
    [
      "served by",
      join(map((s) -> s[:by], filter((s) -> s[:key] == e[:key], served)), ", ")
    ]
  ]
  join(
    append(
      [
        "#{mark(
  if ended?(e)
    "ended"
  else
    e[:stands]
  end
)} #{e[:key]}: #{e[:says]}",
        "   #{dates(e)}"
      ],
      map(
        (r) -> "   #{first(r)}: #{second(r)}",
        reject((r) -> is_blank(to_s(second(r))), rows)
      ),
      map(event_line, events([e]))
    ),
    line_break
  )
end

@doc """
event_line: an event as one line.

    event_line({on: "2026-02-03", what: "new", key: "a:x", text: "s"}) #=> "➕ 2026-02-03 a:x: s"
"""
def event_line(v)
  "#{event_mark(v[:what])} #{v[:on]} #{v[:key]}: #{v[:text]}"
end

@doc """
changed: how the philosophies changed since a day, the newest last.
"""
def changed(all, since)
  if not is_blank(since) and day(since).nil?
    {status: exit_status(:usage), err: "--since is no day: #{since}"}
  else
    lines = map(
      event_line,
      filter(
        fn(v)
          is_blank(since) or day(v[:on]) != nil and not earlier?(v[:on], since)
        end,
        events(entries_of(all))
      )
    )
    {
      status: 0,
      line: if is_empty(lines)
        "nothing changed since #{since}"
      else
        join(lines, line_break)
      end
    }
  end
end

@doc """
old: the standing records that nobody read again for some days, the longest first. It informs and never fails: a date moved without a reading is worse than an old one.
"""
def old(world, all, days)
  aged = filter(
    (p) -> second(p) > days,
    map(
      (e) -> [e, days_since(e[:seen], world.today)],
      filter((e) -> not ended?(e) and day(e[:seen]) != nil, entries_of(all))
    )
  )
  {
    status: 0,
    line: if is_empty(aged)
      "✅ every record was read in the last #{to_s(days)} days"
    else
      join(
        map(
          fn(p)
            "⚠️ #{first(p)[:key]}: not read again for #{to_s(second(p))} days"
          end,
          reverse(sort_stable_by(second, aged))
        ),
        line_break
      )
    end
  }
end

@doc """
leaning: the standing records that rest on a record, straight or through others.

    map((e) -> e[:key], leaning([{key: "a", rests: []}, {key: "b", rests: ["a"]}, {key: "c", rests: ["b"]}], "a")) #=> ["b", "c"]
"""
def leaning(entries, key)
  standing = reject(ended?, entries)
  g = graph(flat_map(standing, (e) -> map((r) -> [e[:key], r], e[:rests])), {})
  filter(
    fn(e)
      member?(e[:key], nodes(g)) and
        e[:key] != key and
        member?(key, reachable(g, e[:key]))
    end,
    standing
  )
end

@doc """
asked: each standing belief with a probe asked at its source. One that no longer holds names every record that leans on it and everything that serves one of them, since those rest on it too.
"""
def asked(world, all)
  entries = entries_of(all)
  beliefs = filter((e) -> e[:kind] == :beliefs and not ended?(e), entries)
  served = served_by(world, all)
  read = map(
    (e) -> [e, proof_reading(world, {proof: to_s(e[:probe])})],
    probed(beliefs)
  )
  state = (r) -> second(r)[:verdict]
  fell = filter((r) -> state(r) == :pending or state(r) == :failed, read)
  dark = filter((r) -> state(r) == :unknown, read)
  {
    status: if not is_empty(fell)
      1
    elsif not is_empty(dark)
      2
    else
      0
    end,
    line: join(
      append(
        map((r) -> fallen_text(first(r), second(r), entries, served), fell),
        map((r) -> "❔ #{first(r)[:key]}: not known: #{second(r)[:why]}", dark),
        map(
          (r) -> "✅ #{first(r)[:key]}: #{second(r)[:why]}",
          filter((r) -> state(r) == :done, read)
        ),
        [
          "#{to_s(size(read))} of #{to_s(size(beliefs))} beliefs say where to ask; #{to_s(size(fell))} no longer hold, #{to_s(size(dark))} not known"
        ]
      ),
      line_break
    )
  }
end

@doc """
fallen_text: the lines for a belief that no longer holds: what was seen, what leans on it, what serves them.
"""
def fallen_text(e, reading, entries, served)
  over = map((o) -> o[:key], leaning(entries, e[:key]))
  used = unique(
    map(
      (s) -> s[:by],
      filter((s) -> member?(s[:key], append([e[:key]], over)), served)
    )
  )
  join(
    append(
      [
        "❌ #{e[:key]} no longer holds: #{e[:says]}",
        "   falls when: #{e[:falls]}",
        "   seen now: #{reading[:why]}"
      ],
      if is_empty(over)
        []
      else
        ["   leans on it: #{join(over, ", ")}"]
      end,
      if is_empty(used)
        []
      else
        ["   serves it: #{join(used, ", ")}"]
      end
    ),
    line_break
  )
end

@doc """
verb_line: the words each verb takes, or nil for another verb.

    verb_line("walk") #=> nil
"""
def verb_line(verb)
  files = {name: :files, many: true, about: "a philosophy, FILE.b"}
  get(
    {
      "ask" => {
        name: "shinchoku why ask",
        about: "each belief with a probe asked at its source: exit 1 when one no longer holds, 2 when one is not known",
        positional: [files]
      },
      "show" => {
        name: "shinchoku why show",
        about: "one belief or word whole: its history, what it carries, what serves it",
        positional: [{name: :id, about: "ID or NAME:ID"}, files]
      },
      "changed" => {
        name: "shinchoku why changed",
        about: "what is new, what changed and what ended, by day",
        flags: {since: {default: "", about: "from this day on"}},
        positional: [files]
      },
      "old" => {
        name: "shinchoku why old",
        about: "what nobody read again for some days",
        flags: {days: {default: 90, about: "how many days"}},
        positional: [files]
      },
      "check" => {
        name: "shinchoku why check",
        about: "a line for each law that is broken, and exit 1",
        positional: [files]
      },
      "render" => {
        name: "shinchoku why render",
        about: "write the page and the lock of a philosophy beside it",
        flags: {
          check: {default: false, about: "write nothing, refuse a stale page"}
        },
        positional: [{name: :file, about: "a philosophy, FILE.b"}]
      }
    },
    verb
  )
end

def usage()
  join_lines(
    [
      "usage: shinchoku why show ID FILE...",
      "       shinchoku why changed [--since DAY] FILE...",
      "       shinchoku why old [--days N] FILE...",
      "       shinchoku why ask FILE...",
      "       shinchoku why check FILE...",
      "       shinchoku why render FILE [--check]"
    ]
  )
end

@doc """
answer: a verb's answer from the philosophies of its files.
"""
def answer(world, verb, opts)
  if verb == "render"
    render(world, philosophy_at(world, opts[:file]), opts[:check])
  else
    all = load(world, opts[:files])
    if verb == "show"
      show(world, all, opts[:id])
    elsif verb == "changed"
      changed(all, opts[:since])
    elsif verb == "old"
      old(world, all, opts[:days])
    elsif verb == "ask"
      asked(world, all)
    else
      check(world, all)
    end
  end
end

@doc """
door: `shinchoku why` with its words, answered as {status, line} or {status, err}; a philosophy that cannot be read is exit 2.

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
        {status: 2, err: "shinchoku why #{verb}: #{squish(e.message)}"}
      end
    end
  end
end

def record_text(id, rest)
  entry_text(
    id,
    "says: \"#{id} is so\", because: \"we saw #{id}\", since: \"2026-02-03\", seen: \"2026-02-10\", ",
    rest
  )
end

def belief_text(id, rest)
  record_text(id, "stands: \"measured\", falls: \"#{id} is not so\"#{rest}")
end

def philosophy_text(name, beliefs, held)
  unlines(
    [
      "@moduledoc \"\"\"",
      "#{name}: how we make tea. Long form: TEA.md",
      "\"\"\"",
      "",
      "def beliefs()",
      "  [",
      join(beliefs, unlines([","])),
      "  ]",
      "end",
      "",
      "def words()",
      "  [",
      join(held, unlines([","])),
      "  ]",
      "end"
    ]
  )
end

@doc """
project: a project on disk read by the real parser: `philosophy/NAME.b` for each pair, and other files by their path.
"""
def project(philosophies, others)
  dir = temp_dir("why")
  map(
    fn(f)
      path = path_join(dir, first(f))
      mkdir_p(path_dirname(path))
      write_file(path, second(f))
    end,
    append(
      map((p) -> ["philosophy/#{first(p)}", second(p)], philosophies),
      others
    )
  )
  merge(host, {dir:, today: "2026-03-01"})
end

@doc """
in_folder: the words of a command line, each blue file among them read from this folder of a fixture's checkout.

    in_folder({dir: "/r"}, "cases", ["check", "tea.b"]) #=> ["check", "/r/cases/tea.b"]
"""
def in_folder(world, folder, args)
  map(
    fn(a)
      if ends_with?(a, ".b")
        path_join(path_join(world.dir, folder), a)
      else
        a
      end
    end,
    args
  )
end

def on_why(world, args)
  door(world, in_folder(world, "philosophy", args))
end

@doc """
judged: what `check` says of one philosophy whose page and lock were just written.
"""
def judged(beliefs, held)
  w = project([["tea.b", philosophy_text("tea", beliefs, held)]], [])
  on_why(w, %w[render tea.b])
  on_why(w, %w[check tea.b])
end

test "a sound philosophy holds the laws, and its page shows beliefs, words and how they came", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  w = project(
    [
      [
        "tea.b",
        philosophy_text(
          "tea",
          [
            belief_text("warm", ""),
            belief_text("slow", ", rests: [\"warm\", \"cup\"]")
          ],
          [
            record_text(
              "cup",
              "also: [\"mug\"], apart: \"a glass\", held: \"shop::cup\""
            )
          ]
        )
      ]
    ],
    []
  )
  unlocked = on_why(w, %w[check tea.b])
  assert unlocked[:status] == 1
  assert includes(
    unlocked[:line],
    "tea:warm version 1: it is not in the lock yet"
  )
  assert on_why(w, %w[render tea.b])[:status] == 0
  assert on_why(w, %w[check tea.b]) ==
    {status: 0, line: "✅ 2 beliefs and 1 words hold the laws"}
  text = read_file(path_join(w.dir, "philosophy/tea.md"))
  assert includes(text, "# tea: how we make tea")
  assert includes(
    text,
    "| 🟢 | **warm** | warm is so | we saw warm | warm is not so | v1 · 2026-02-03 · seen 2026-02-10 |"
  )
  assert includes(text, "| **cup** | cup is so | a glass | shop::cup | mug |")
  assert includes(text, "  tea_warm[\"warm\"] --> tea_slow")
  assert includes(text, "| ➕ | 2026-02-03 | cup | cup is so |")
end

test "a text that changed without its history is refused, and the lock is not written over it", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  w = project(
    [["tea.b", philosophy_text("tea", [belief_text("warm", "")], [])]],
    []
  )
  assert on_why(w, %w[render tea.b])[:status] == 0
  lock = read_file(path_join(w.dir, "philosophy/tea.lock"))
  write_program(
    path_join(w.dir, "philosophy/tea.b"),
    replace(
      philosophy_text("tea", [belief_text("warm", "")], []),
      "warm is so",
      "cold is so"
    )
  )
  said = "tea:warm version 1: its text changed and its history does not say so"
  written = on_why(w, %w[render tea.b])
  assert written[:status] == 1
  assert includes(written[:line], said)
  assert includes(on_why(w, %w[check tea.b])[:line], said)
  assert read_file(path_join(w.dir, "philosophy/tea.lock")) == lock
end

test "a text that changed with its history is a new version, and the page tells the day and the reason", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  w = project(
    [["tea.b", philosophy_text("tea", [belief_text("warm", "")], [])]],
    []
  )
  on_why(w, %w[render tea.b])
  write_program(
    path_join(w.dir, "philosophy/tea.b"),
    philosophy_text(
      "tea",
      ["{id: \"warm\", says: \"hot is so\", because: \"we saw it\", stands: \"read\", falls: \"never\", since: \"2026-02-03\", seen: \"2026-02-12\", was: [{says: \"warm is so\", until: \"2026-02-12\", why: \"we measured\"}]}"],
      []
    )
  )
  assert on_why(w, %w[render tea.b])[:status] == 0
  assert on_why(w, %w[check tea.b])[:status] == 0
  text = read_file(path_join(w.dir, "philosophy/tea.md"))
  assert includes(text, "| v2 · 2026-02-03 · seen 2026-02-12 |") or
    includes(text, "v2 · 2026-02-03 · seen 2026-02-12 |")
  assert includes(text, "| ✏️ | 2026-02-12 | warm | hot is so (we measured) |")
  o = on_why(w, %w[changed --since 2026-02-10 tea.b])
  assert o[:line] == "✏️ 2026-02-12 tea:warm: hot is so (we measured)"
end

test "a record that is gone is refused; one that ended stays, with what took its place", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  both = [belief_text("warm", ""), belief_text("slow", "")]
  w = project([["tea.b", philosophy_text("tea", both, [])]], [])
  on_why(w, %w[render tea.b])
  write_program(
    path_join(w.dir, "philosophy/tea.b"),
    philosophy_text("tea", [belief_text("warm", "")], [])
  )
  assert includes(
    on_why(w, %w[check tea.b])[:line],
    "tea:slow version 1: it is gone"
  )
  write_program(
    path_join(w.dir, "philosophy/tea.b"),
    philosophy_text(
      "tea",
      [
        belief_text("warm", ""),
        belief_text(
          "slow",
          ", ended: {on: \"2026-02-20\", why: \"it was the heat\", how: \"replaced\", now: \"warm\"}"
        )
      ],
      []
    )
  )
  assert on_why(w, %w[render tea.b])[:status] == 0
  assert on_why(w, %w[check tea.b])[:status] == 0
  assert includes(
    read_file(path_join(w.dir, "philosophy/tea.md")),
    "| ➖ | slow: slow is so | it was the heat | tea:warm |"
  )
end

test "nothing that stands may rest on what ended, on what nobody wrote, or on itself in a ring", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  ended_ = ", ended: {on: \"2026-02-20\", why: \"old\", how: \"replaced\", now: \"warm\"}"
  said = get(
    judged(
      [
        belief_text("warm", ""),
        belief_text("slow", ended_),
        belief_text("deep", ", rests: [\"slow\", \"none\"]"),
        belief_text("left", ", rests: [\"right\"]"),
        belief_text("right", ", rests: [\"left\"]")
      ],
      []
    ),
    :line
  )
  assert includes(
    said,
    "tea:deep: it rests on tea:slow, which ended; tea:warm took its place"
  )
  assert includes(
    said,
    "tea:deep: it rests on tea:none, which no file here has"
  )
  assert includes(said, "they rest on each other")
end

test "an end needs a day, a reason, a known way and an heir that stands", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  said = get(
    judged(
      [
        belief_text("a", ", ended: {on: \"soon\", why: \"\", how: \"lost\"}"),
        belief_text(
          "b",
          ", ended: {on: \"2026-02-20\", why: \"x\", how: \"replaced\", now: \"a\"}"
        ),
        belief_text(
          "c",
          ", ended: {on: \"2026-02-20\", why: \"x\", how: \"same\", now: \"gone\"}"
        ),
        belief_text(
          "d",
          ", ended: {on: \"2026-02-20\", why: \"x\", how: \"maybe\"}"
        ),
        belief_text(
          "e",
          ", ended: {on: \"2026-01-20\", why: \"x\", how: \"none\", now: \"a\"}"
        ),
        belief_text("f", ", ended: \"yes\"")
      ],
      []
    ),
    :line
  )
  assert includes(said, "tea:a: it ended on no day")
  assert includes(said, "tea:a: it ended without a reason")
  assert includes(
    said,
    "tea:a: `how` it ended is none of same, replaced, maybe, none"
  )
  assert includes(said, "tea:b: tea:a took its place, and that ended too")
  assert includes(
    said,
    "tea:c: tea:gone took its place, and no file here has it"
  )
  assert includes(said, "tea:d: `now` does not say what took its place")
  assert includes(said, "tea:e: it ended before it began")
  assert includes(said, "tea:e: nothing took its place, and `now` names tea:a")
  assert includes(said, "tea:f: `ended` is no record")
end

test "one name has one meaning, and one id stands once", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  said = get(
    judged(
      [belief_text("warm", ""), belief_text("warm", "")],
      [
        record_text("cup", "also: [\"Mug\"]"),
        record_text("mug", ""),
        record_text("pot", "also: [\"pot\"]")
      ]
    ),
    :line
  )
  assert includes(said, "mug: 2 words answer to it: tea:cup, tea:mug")
  assert includes(said, "tea:warm: it stands twice")
  assert not includes(said, "pot:")
end

test "a belief says what it stands on and what would show it wrong; a choice of ours needs no such thing", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  said = get(
    judged(
      [
        record_text("a", "stands: \"measured\""),
        record_text("b", "stands: \"hoped\""),
        record_text("c", ""),
        record_text("d", "stands: \"chosen\""),
        record_text(
          "e",
          "stands: \"chosen\", version: 3, mood: \"good\", rests: \"d\""
        )
      ],
      []
    ),
    :line
  )
  assert includes(said, "tea:a: it has no `falls`")
  assert includes(said, "tea:b: it stands on `hoped`")
  assert includes(said, "tea:c: it has no `stands`")
  assert not includes(said, "tea:d:")
  assert includes(
    said,
    "tea:e: `version` is typed, and it is counted from `was`"
  )
  assert includes(said, "tea:e: `mood` is no field of a belief")
  assert includes(said, "tea:e: `rests` is not a list")
end

test "the days of a record are days and run forward", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  said = get(
    judged(
      [
        "{id: \"a\", says: \"x\", because: \"y\", stands: \"chosen\", since: \"2026-02-31\", seen: \"2026-03-01\"}",
        "{id: \"b\", says: \"x\", because: \"y\", stands: \"chosen\", since: \"2026-02-20\", seen: \"2026-02-10\"}",
        "{id: \"c\", says: \"x\", because: \"y\", stands: \"chosen\", since: \"2026-02-20\", seen: \"2026-02-21\", was: [{says: \"w\", until: \"2026-02-01\", why: \"\"}]}"
      ],
      []
    ),
    :line
  )
  assert includes(said, "tea:a: `since` is no day: 2026-02-31")
  assert includes(
    said,
    "tea:b: `seen` 2026-02-10 lies before `since` 2026-02-20"
  )
  assert includes(
    said,
    "tea:c: `until` 2026-02-01 lies before `since` 2026-02-20"
  )
  assert includes(said, "tea:c: an old text has no `why`")
end

test "a promise and a step may serve only a belief that stands, and show names who serves it", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  ended_ = ", ended: {on: \"2026-02-20\", why: \"old\", how: \"replaced\", now: \"warm\"}"
  w = project(
    [
      [
        "tea.b",
        philosophy_text(
          "tea",
          [belief_text("warm", ""), belief_text("slow", ended_)],
          []
        )
      ]
    ],
    [
      [
        "spec/shiyou/shiyou.b",
        unlines(
          [
            "def promises()",
            "  [{name: \"the cup is warm\", says: \"warm\", serves: [\"tea:warm\"]}, {name: \"late\", says: \"l\", serves: \"tea:slow\"}]",
            "end"
          ]
        )
      ],
      [
        "roadmap/house.b",
        unlines(
          [
            "def steps()",
            "  [{id: \"roof\", says: \"r\", serves: [\"tea:warm\", \"tea:nobody\", \"other:x\"]}]",
            "end"
          ]
        )
      ]
    ]
  )
  on_why(w, %w[render tea.b])
  said = on_why(w, %w[check tea.b])[:line]
  assert includes(
    said,
    "shiyou/shiyou.b late serves tea:slow, which ended; tea:warm took its place"
  )
  assert includes(
    said,
    "roadmap/house.b roof serves tea:nobody, which no file here has"
  )
  assert not includes(said, "other:x")
  assert includes(
    on_why(w, %w[show warm tea.b])[:line],
    "served by: roadmap/house.b roof, shiyou/shiyou.b the cup is warm"
  )
end

test "what nobody read again for long is named and fails nothing", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  w = project(
    [
      [
        "tea.b",
        philosophy_text(
          "tea",
          [belief_text("warm", "")],
          [record_text("cup", "")]
        )
      ]
    ],
    []
  )
  assert on_why(w, %w[old --days 30 tea.b]) ==
    {status: 0, line: "✅ every record was read in the last 30 days"}
  o = on_why(w, %w[old --days 10 tea.b])
  assert o[:status] == 0
  assert includes(o[:line], "⚠️ tea:warm: not read again for 19 days")
end

test "a philosophy is data: a missing file, one that would have to be run, one with nothing in it and two of one name are refused", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  w = project(
    [
      [
        "run.b",
        unlines(["def beliefs()", "  [{id: read_file(\"/etc/hosts\")}]", "end"])
      ],
      ["bare.b", unlines(["def other()", "  1", "end"])],
      ["flat.b", unlines(["def beliefs()", "  [1]", "end"])],
      ["a/tea.b", philosophy_text("tea", [belief_text("warm", "")], [])],
      ["b/tea.b", philosophy_text("tea", [belief_text("warm", "")], [])]
    ],
    []
  )
  assert includes(on_why(w, %w[check none.b])[:err], "no such")
  assert includes(
    on_why(w, %w[check run.b])[:err],
    "this would have to be run: read_file"
  )
  assert includes(
    on_why(w, %w[check bare.b])[:err],
    "it defines no `beliefs` and no `words`"
  )
  assert includes(
    on_why(w, %w[check flat.b])[:err],
    "`beliefs` is not a list of records"
  )
  o = on_why(w, %w[check a/tea.b b/tea.b])
  assert o[:status] == 2
  assert includes(o[:err], "two files are the philosophy tea")
end

test "the door refuses no verb, a wrong one and no file; an unknown record and a wrong day are said", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  w = project(
    [["tea.b", philosophy_text("tea", [belief_text("warm", "")], [])]],
    []
  )
  assert door(w, [])[:status] == 64
  assert door(w, ["walk"])[:status] == 64
  assert door(w, ["check"])[:status] == 64
  assert on_why(w, %w[show b tea.b]) ==
    {status: 1, err: "no belief or word b in tea"}
  assert on_why(w, %w[changed --since soon tea.b])[:status] == 64
  on_why(w, %w[render tea.b])
  write_file(path_join(w.dir, "philosophy/tea.md"), "x")
  assert on_why(w, %w[render tea.b --check])[:status] == 1
  assert includes(on_why(w, %w[check tea.b])[:line], "stale")
end

test "a belief may rest on another subject, and each page names the other one in full", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  w = project(
    [
      [
        "tea.b",
        philosophy_text(
          "tea",
          [belief_text("warm", ", rests: [\"shop:till\"]")],
          []
        )
      ],
      ["shop.b", philosophy_text("shop", [], [record_text("till", "")])]
    ],
    [["roadmap/open.b", unlines(["def steps()", "  [{id: \"door\"}]", "end"])]]
  )
  on_why(w, %w[render tea.b])
  on_why(w, %w[render shop.b])
  assert on_why(w, %w[check tea.b shop.b]) ==
    {status: 0, line: "✅ 1 beliefs and 1 words hold the laws"}
  assert includes(
    read_file(path_join(w.dir, "philosophy/tea.md")),
    "  shop_till[\"shop:till\"] --> tea_warm"
  )
  bare = read_file(path_join(w.dir, "philosophy/shop.md"))
  assert includes(bare, "## The words")
  assert not includes(bare, "## What we believe")
  shown = on_why(w, %w[show till tea.b shop.b])[:line]
  assert includes(shown, "carries: tea:warm")
  assert not includes(shown, "stands on")
end

test "a page tells the twelve newest changes and says how many are older", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  many = map((n) -> record_text("cup-#{to_s(n)}", ""), range(1, 15))
  w = project([["tea.b", philosophy_text("tea", [], many)]], [])
  on_why(w, %w[render tea.b])
  text = read_file(path_join(w.dir, "philosophy/tea.md"))
  assert includes(text, "2 older: `shinchoku why changed tea.b`.")
  assert size(split(text, "| ➕ |")) == 13
end

test "what ended with nothing in its place says so, and show tells that it ended", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  w = project(
    [
      [
        "tea.b",
        philosophy_text(
          "tea",
          [
            belief_text(
              "slow",
              ", ended: {on: \"2026-02-20\", why: \"nobody waits\", how: \"none\"}"
            )
          ],
          []
        )
      ]
    ],
    []
  )
  on_why(w, %w[render tea.b])
  assert on_why(w, %w[check tea.b])[:status] == 0
  assert includes(
    read_file(path_join(w.dir, "philosophy/tea.md")),
    "| ➖ | slow: slow is so | nobody waits | nothing |"
  )
  assert starts_with?(on_why(w, %w[show slow tea.b])[:line], "➖ tea:slow")
end

test "a word with a field of a belief is refused as a word", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  o = judged([], [record_text("cup", "stands: \"chosen\"")])
  assert o[:status] == 1
  assert includes(o[:line], "`stands` is no field of a word")
end

test "a file blue cannot read, a day without news and a call for help are told plainly", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  w = project(
    [
      ["tea.b", philosophy_text("tea", [belief_text("warm", "")], [])],
      ["torn.b", "def beliefs("]
    ],
    []
  )
  torn = on_why(w, %w[check torn.b])
  assert torn[:status] == 2
  assert includes(torn[:err], "torn.b: blue: parse error: 1:13")
  assert on_why(w, %w[changed --since 2026-02-20 tea.b]) ==
    {status: 0, line: "nothing changed since 2026-02-20"}
  help = door(w, %w[check --help])
  assert help[:status] == 0
  assert includes(help[:line], "a line for each law that is broken")
  wrong = on_why(w, %w[check --fast tea.b])
  assert wrong[:status] == 64
  assert includes(wrong[:err], "fast")
end

test "verb_line"
  assert verb_line("walk").nil?
end

test "event_line"
  assert event_line({on: "2026-02-03", what: "new", key: "a:x", text: "s"}) ==
    "➕ 2026-02-03 a:x: s"
end

test "dates"
  assert dates({since: "2026-02-03", seen: "2026-02-10", was: []}) ==
    "v1 · 2026-02-03 · seen 2026-02-10"
end

test "event_mark"
  assert event_mark("new") == "➕"
end

test "flat_strings"
  assert flat_strings("a") == ["a"]
  assert flat_strings(%w[list a b]) == %w[a b]
  assert flat_strings([]) == []
end

test "calls"
  assert calls({id: "Cup", also: ["mug"]}) == %w[cup mug]
end

test "heir_text"
  assert heir_text({name: "a", ended: {now: "y"}}) == "; a:y took its place"
end

test "successor"
  assert successor({name: "tea", ended: {now: "cup"}}) == "tea:cup"
  assert successor({name: "tea", ended: {now: "shop:till"}}) == "shop:till"
end

test "ended?"
  assert ended?({ended: {on: "2026-02-03"}}) == true
end

test "entries_of"
  assert entries_of([{entries: [1]}, {entries: [2]}]) == [1, 2]
end

test "take_day"
  assert take_day("2026-02-03T04:05:06Z") == "2026-02-03"
end

test "in_folder"
  assert in_folder({dir: "/r"}, "cases", %w[check tea.b]) ==
    %w[check /r/cases/tea.b]
end

test "lock_path"
  assert lock_path("/r/tea.b") == "/r/tea.lock"
end

test "numbered"
  assert numbered((x, n) -> [n, x], %w[a b]) == [[1, "a"], [2, "b"]]
end

test "print_of"
  assert print_of("a  b") == print_of("a b") == true
end

test "texts_of"
  assert texts_of({says: "new", was: [{says: "old"}]}) == %w[old new]
end

test "version_of"
  assert version_of({was: []}) == 1
end

test "listed"
  assert listed({a: [1]}, :a) == [1]
end

test "entry"
  assert entry("tea", :words, {id: "cup"})[:key] == "tea:cup"
end

test "days_since"
  assert days_since("2026-02-03", "2026-02-10") == 7
end

test "day"
  assert day("2026-02-03") == [2026, 2, 3]
end

test "mark_word"
  assert mark_word("read") == "read in a source"
end

test "mark"
  assert mark("measured") == "🟢"
end

test "a probe is asked at its source, and a belief that fell names all that leans on it and serves it", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  w = project(
    [
      [
        "tea.b",
        philosophy_text(
          "tea",
          [
            belief_text("warm", ", probe: \"sql:select warm\""),
            belief_text("slow", ", rests: [\"warm\"]"),
            belief_text("late", ", rests: [\"slow\"]"),
            belief_text("cheap", ", probe: \"sql:select cheap\""),
            belief_text("far", ", probe: \"sql:select far\"")
          ],
          [record_text("cup", "")]
        )
      ]
    ],
    [
      [
        "spec/shiyou/shiyou.b",
        unlines(
          [
            "def promises()",
            "  [{name: \"the last guest is served\", serves: [\"tea:late\"]}]",
            "end"
          ]
        )
      ]
    ]
  )
  asked_with = fn(rows)
    played = fake(rows)
    on_why(
      merge(
        w,
        {
          run: fn(ms, argv)
            if first(argv) == self_exe
              exec_within(ms, *argv)
            else
              (played.run)(ms, argv)
            end
          end
        }
      ),
      %w[ask tea.b]
    )
  end
  o = asked_with(
    [
      ["select warm", [says("false|3 of 12 cups")]],
      ["select cheap", [says("true")]],
      ["select far", [says("null|2 cups, 20 wanted")]]
    ]
  )
  assert o[:status] == 1
  assert includes(o[:line], "❌ tea:warm no longer holds: warm is so")
  assert includes(o[:line], "falls when: warm is not so")
  assert includes(o[:line], "seen now: the query answers false: 3 of 12 cups")
  assert includes(o[:line], "leans on it: tea:slow, tea:late")
  assert includes(
    o[:line],
    "serves it: shiyou/shiyou.b the last guest is served"
  )
  assert includes(o[:line], "✅ tea:cheap")
  assert includes(
    o[:line],
    "❔ tea:far: not known: the query answers neither true nor false: 2 cups, 20 wanted"
  )
  assert includes(
    o[:line],
    "3 of 5 beliefs say where to ask; 1 no longer hold, 1 not known"
  )
  dark = asked_with(
    [
      ["select warm", [says("true")]],
      ["select cheap", [says("true")]],
      ["select far", [errs(1, "no such table")]]
    ]
  )
  assert dark[:status] == 2
  assert includes(dark[:line], "❔ tea:far: not known: no such table")
  assert asked_with([["select", [says("true")]]])[:status] == 0
  alone = asked_with(
    [["select cheap", [says("false")]], ["select", [says("true")]]]
  )
  assert alone[:status] == 1
  assert includes(alone[:line], "❌ tea:cheap no longer holds")
  assert not includes(alone[:line], "leans on it")
  assert not includes(alone[:line], "serves it")
end

test "a probe has a known form and a `falls` to look for, and asks no person", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  said = (rest) -> judged([belief_text("warm", rest)], [])
  assert said(", probe: \"sql:select true\"")[:status] == 0
  assert includes(
    said(", probe: \"look it is warm\"")[:line],
    "no person's word"
  )
  assert includes(
    said(", probe: \"sql:drop table a\"")[:line],
    "does not read as sql:SELECT ..."
  )
  chosen = judged(
    [record_text("slow", "stands: \"chosen\", probe: \"sql:select true\"")],
    []
  )
  assert chosen[:status] == 1
  assert includes(chosen[:line], "no `falls` to say what the probe looks for")
end

test "what was turned down stands on the page with its reason, and one without a reason is refused", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  w = project(
    [
      [
        "tea.b",
        philosophy_text(
          "tea",
          [
            belief_text(
              "warm",
              ", probe: \"sql:select true\", instead: [{what: \"a pot for all\", why: \"it is cold for the last guest\"}]"
            ),
            belief_text("slow", "")
          ],
          []
        )
      ]
    ],
    []
  )
  on_why(w, %w[render tea.b])
  text = read_file(path_join(w.dir, "philosophy/tea.md"))
  assert includes(
    text,
    "| a pot for all | it is cold for the last guest | warm |"
  )
  assert includes(text, "🔎 asked at its source")
  assert includes(text, "| 🔎 warm is not so |")
  assert includes(text, "| slow is not so |")
  assert on_why(w, %w[check tea.b])[:status] == 0
  assert includes(
    on_why(w, %w[show warm tea.b])[:line],
    "instead of: a pot for all (it is cold for the last guest)"
  )
  bare = judged([belief_text("warm", ", instead: [{what: \"a pot\"}]")], [])
  assert bare[:status] == 1
  assert includes(
    bare[:line],
    "`instead` holds records of `what` was turned down and `why`"
  )
  plain = project(
    [["tea.b", philosophy_text("tea", [belief_text("warm", "")], [])]],
    []
  )
  on_why(plain, %w[render tea.b])
  old_page = read_file(path_join(plain.dir, "philosophy/tea.md"))
  assert not includes(old_page, "🔎")
  assert not includes(old_page, "turned down")
end
