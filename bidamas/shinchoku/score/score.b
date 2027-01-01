@moduledoc """
score (点) — how whole the knowledge of a project is: why, what, next and the questions that prove it, counted from the files of its checkout, with what is missing.

Nothing of it is written down: a score is a reading of today. It asks no
model and no network, so it says how much there is and how old it is, and
never that it is right; `why ask` and `cases results` say that.

    parts_of({why: 3, what: 0, next: 1, cases: 0}) #=> 2
"""

use("hikisuu", [:outcome])
use("junjo", [:sort_stable_by])
use("kyohi", [:exit_status])
use("moji", %i[after_first includes squish strip_suffix])
use("retsu", %i[count_where first flat_map is_empty reject size])
use("ronri", [:every])
use("settei", [:merge])

use(
  "shinchoku/rinen",
  %i[
    day
    days_since
    ended?
    entries_of
    erased_forms
    philosophy_at
    probed
    records_in
  ]
)

use("shinchoku/road", [:table_cell])

PARTS = %i[why what next cases]

FOLDERS = {
  why: "philosophy",
  what: "spec/shiyou",
  next: "roadmap",
  cases: "cases"
}

@doc """
parts_of: how many of the four parts a project has.

    parts_of({why: 1, what: 1, next: 1, cases: 1}) #=> 4
"""
def parts_of(row)
  count_where((p) -> get(row, p) > 0, PARTS)
end

@doc """
files_in: the blue files of a folder of a project, without tests of other tools or anything below it that is no blue.
"""
def files_in(world, root, part)
  sort_stable_by(
    (f) -> f,
    filter(
      (f) -> ends_with?(f, ".b"),
      (world.tree)(path_join(root, get(FOLDERS, part)))
    )
  )
end

@doc """
counted: how many records the files of a part hold under a name; a file whose list is worked out and not written counts as one.
"""
def counted(world, files, names)
  reduce(
    fn(acc, f)
      forms = read_forms(erased_forms(world, f))
      n = reduce(
        fn(sum, name)
          held = records_in(forms, name) rescue nil
          if held.nil?
            sum + 1
          else
            sum + size(reject(ended?, held))
          end
        end,
        0,
        names
      )
      acc + n
    end,
    0,
    files
  )
end

@doc """
scored: a project as its counts: the records of each part, and of its beliefs how many say where to ask, how many choices name no other way, how many nobody read again for `days` days.
"""
def scored(world, root, days)
  why = files_in(world, root, :why)
  entries = reject(ended?, entries_of(map((f) -> philosophy_at(world, f), why)))
  beliefs = filter((e) -> e[:kind] == :beliefs, entries)
  {
    name: path_basename(root),
    why: size(entries),
    what: counted(world, files_in(world, root, :what), %w[promises owed]),
    next: counted(world, files_in(world, root, :next), ["steps"]),
    cases: counted(world, files_in(world, root, :cases), ["cases"]),
    falsifiable: count_where((e) -> e[:stands] != "chosen", beliefs),
    probed: size(probed(beliefs)),
    chosen: count_where((e) -> e[:stands] == "chosen", beliefs),
    bare: count_where(
      (e) -> e[:stands] == "chosen" and is_empty(e[:instead]),
      beliefs
    ),
    old: count_where(
      (e) -> day(e[:seen]) != nil and days_since(e[:seen], world.today) > days,
      entries
    )
  }
end

@doc """
missing: what a project lacks, one sentence each, the one that helps most first.

    missing({why: 1, what: 1, next: 1, cases: 1, falsifiable: 1, probed: 1, bare: 0, old: 0}, 90) #=> []
"""
def missing(row, days)
  append(
    flat_map(
      [
        [:what, "no `spec/shiyou`: what it is, keeps and owes"],
        [:cases, "no `cases/`: the next wrong answer becomes the first case"],
        [:why, "no `philosophy/`: why it goes this way, and its words"],
        [:next, "no `roadmap/`: fine when no wish is larger than one commit"]
      ],
      fn(p)
        if get(row, first(p)) == 0
          ["➖ #{p[1]}"]
        else
          []
        end
      end
    ),
    if row[:falsifiable] > row[:probed]
      [
        "⚠️ #{to_s(row[:falsifiable] - row[:probed])} of #{to_s(row[:falsifiable])} beliefs that can fall do not say where to ask (`probe`)"
      ]
    else
      []
    end,
    if row[:bare] > 0
      [
        "⚠️ #{to_s(row[:bare])} choices do not say what was turned down (`instead`)"
      ]
    else
      []
    end,
    if row[:old] > 0
      [
        "⚠️ #{to_s(row[:old])} records were not read again for #{to_s(days)} days"
      ]
    else
      []
    end
  )
end

@doc """
roots_of: the projects of a directory: itself when it has a part, else those of its directories that have one; a worktree, which is a second checkout of a project, is passed over.
"""
def roots_of(world, dir)
  has = (d) -> any?((p) -> (world.there)(path_join(d, get(FOLDERS, p))), PARTS)
  if has(dir)
    [dir]
  elsif not (world.there)(dir)
    raise(:not_found, "there is no #{dir}")
  else
    filter(
      (d) -> has(d) and (world.main)(d),
      map((n) -> path_join(dir, n), (world.names)(dir))
    )
  end
end

@doc """
text_of: the score of one project: its four parts and what it lacks.
"""
def text_of(row, days)
  join(
    append(
      [
        "#{row[:name]}: #{to_s(parts_of(row))} of 4 parts · why #{to_s(row[:why])} · what #{to_s(row[:what])} · next #{to_s(row[:next])} · cases #{to_s(row[:cases])}"
      ],
      map((m) -> "  #{m}", missing(row, days))
    ),
    line_break
  )
end

@doc """
table: the scores of many projects as a table, the least whole first.
"""
def table(rows, days)
  shown = fn(n)
    if n == 0
      "➖"
    else
      "✅ #{to_s(n)}"
    end
  end
  join(
    append(
      [
        "| project | parts | why | what | next | cases | where to ask | other way named | not read for #{to_s(days)} days |",
        "|---|---|---|---|---|---|---|---|---|"
      ],
      map(
        fn(r)
          "| #{table_cell(r[:name], 60)} | #{to_s(parts_of(r))}/4 | #{shown(r[:why])} | #{shown(r[:what])} | #{shown(r[:next])} | #{shown(r[:cases])} | #{to_s(r[:probed])}/#{to_s(r[:falsifiable])} | #{to_s(r[:chosen] - r[:bare])}/#{to_s(r[:chosen])} | #{to_s(r[:old])} |"
        end,
        sort_stable_by(parts_of, rows)
      )
    ),
    line_break
  )
end

@doc """
host: the world of this machine: the philosophy's, with where it stands, the names in a directory and whether a checkout is the first one of its repo.
"""
def host()
  merge(
    shinchoku::rinen::host,
    {
      here: cwd,
      names: (dir) -> sort_stable_by((n) -> n, ls(dir)),
      main: (dir) -> is_dir?(path_join(dir, ".git"))
    }
  )
end

def usage()
  "usage: shinchoku score [--days N] DIRECTORY..."
end

@doc """
door: `shinchoku score` with its words, answered as {status, line, err}: one project in full, many as a table. A project that cannot be read is named and hides no other.

    get(door({}, []), :status) #=> 64
"""
def door(world, args)
  o = outcome(
    args,
    {
      name: "shinchoku score",
      about: "how whole the knowledge of a project is: why, what, next and cases, and what is missing",
      flags: {
        days: {default: 90, about: "after how many days a record is old"}
      },
      positional: [
        {
          name: :dirs,
          many: true,
          about: "a project, or a directory of projects"
        }
      ]
    }
  )
  if o[:kind] == :usage
    {status: o[:status], err: o[:text]}
  elsif o[:kind] != :run
    {status: 0, line: o[:text]}
  elsif is_empty(o[:opts][:dirs])
    {status: exit_status(:usage), err: usage}
  else
    begin
      read_all(world, o[:opts])
    rescue e
      {status: 2, err: "shinchoku score: #{squish(e.message)}"}
    end
  end
end

@doc """
read_all: the scores of the projects under the directories, and a line for each that could not be read.
"""
def read_all(world, opts)
  roots = flat_map(
    opts[:dirs],
    (d) -> roots_of(world, strip_suffix(path_join(world.here, d), "/"))
  )
  read = map(
    fn(r)
      begin
        scored(world, r, opts[:days])
      rescue e
        {broken: "❔ #{path_basename(r)}: #{squish(e.message)}"}
      end
    end,
    roots
  )
  rows = reject((r) -> r[:broken] != nil, read)
  broken = filter((b) -> b != nil, map((r) -> r[:broken], read))
  {
    status: if is_empty(roots) or not is_empty(broken)
      2
    else
      0
    end,
    line: if size(rows) == 1
      text_of(first(rows), opts[:days])
    elsif not is_empty(rows)
      table(rows, opts[:days])
    end,
    err: if is_empty(roots)
      "no project with a part under #{join(opts[:dirs], ", ")}"
    elsif not is_empty(broken)
      join(broken, line_break)
    end
  }
end

def belief(id, rest)
  "{id: \"#{id}\", says: \"#{id} is so\", because: \"seen\", since: \"2026-02-03\", seen: \"2026-02-10\"#{rest}}"
end

@doc """
project: a checkout on disk with the files given by their path.
"""
def project(dir, files)
  map(
    fn(f)
      path = path_join(dir, first(f))
      mkdir_p(path_dirname(path))
      if ends_with?(path, ".b")
        write_program(path, f[1])
      else
        write_file(path, f[1])
      end
    end,
    files
  )
  dir
end

def whole_project(dir)
  project(
    dir,
    [
      [".git/HEAD", "ref: refs/heads/main"],
      [
        "philosophy/tea.b",
        unlines(
          [
            "@moduledoc \"\"\"",
            "tea: how we make tea. Long form: TEA.md",
            "\"\"\"",
            "",
            "def beliefs()",
            "  [#{join([belief("warm", ", stands: \"measured\", falls: \"cold\", probe: \"sql:select true\""), belief("slow", ", stands: \"read\", falls: \"fast\""), belief("calm", ", stands: \"chosen\""), belief("small", ", stands: \"chosen\", instead: [{what: \"a pot\", why: \"cold\"}]"), belief("gone", ", stands: \"chosen\", ended: {on: \"2026-02-11\", why: \"no\", how: \"none\"}")], ", ")}]",
            "end"
          ]
        )
      ],
      [
        "spec/shiyou/shiyou.b",
        unlines(
          [
            "def promises()",
            "  [{name: \"a\"}, {name: \"b\"}, {name: \"c\"}]",
            "end",
            "",
            "def owed()",
            "  [{name: \"d\"}, {name: \"e\"}]",
            "end"
          ]
        )
      ],
      [
        "roadmap/tea.b",
        unlines(
          ["def steps()", "  [{id: \"a\"}, {id: \"b\"}, {id: \"c\"}]", "end"]
        )
      ],
      [
        "cases/tea.b",
        unlines(
          [
            "def cases()",
            "  [{id: \"a\"}, {id: \"b\"}, {id: \"old\", ended: {on: \"2026-02-11\", why: \"no\"}}]",
            "end"
          ]
        )
      ]
    ]
  )
end

test "a project is counted by its four parts, and what it lacks is said", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  dir = temp_dir("score")
  whole_project(path_join(dir, "shop"))
  w = merge(host, {today: "2026-03-01"})
  o = door(w, [path_join(dir, "shop")])
  assert o[:status] == 0
  assert includes(
    o[:line],
    "shop: 4 of 4 parts · why 4 · what 5 · next 3 · cases 2"
  )
  assert includes(
    o[:line],
    "⚠️ 1 of 2 beliefs that can fall do not say where to ask"
  )
  assert includes(o[:line], "⚠️ 1 choices do not say what was turned down")
  assert not includes(o[:line], "not read again")
  assert includes(
    door(w, ["--days", "7", path_join(dir, "shop")])[:line],
    "⚠️ 4 records were not read again for 7 days"
  )
end

test "many projects are a table, the least whole first; a second checkout is passed over and a broken one is named", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  dir = temp_dir("score")
  w = merge(host, {today: "2026-03-01"})
  whole_project(path_join(dir, "able"))
  project(
    path_join(dir, "bare"),
    [
      %w[.git/HEAD x],
      ["roadmap/tea.b", unlines(["def steps()", "  worked_out", "end"])]
    ]
  )
  project(path_join(dir, "none"), [%w[.git/HEAD x]])
  project(
    path_join(dir, "able-copy"),
    [
      [".git", "gitdir: x"],
      ["cases/tea.b", unlines(["def cases()", "  []", "end"])]
    ]
  )
  o = door(w, [dir])
  assert o[:status] == 0
  assert includes(
    o[:line],
    "| able | 4/4 | ✅ 4 | ✅ 5 | ✅ 3 | ✅ 2 | 1/2 | 1/2 | 0 |"
  )
  assert includes(o[:line], "| bare | 1/4 | ➖ | ➖ | ✅ 1 | ➖ | 0/0 | 0/0 | 0 |")
  assert includes(after_first(o[:line], "| bare |"), "| able |")
  assert not includes(o[:line], "able-copy")
  assert not includes(o[:line], "| none |")
  project(
    path_join(dir, "torn"),
    [
      %w[.git/HEAD x],
      ["philosophy/tea.b", unlines(["def other()", "  []", "end"])]
    ]
  )
  broken = door(w, [dir])
  assert broken[:status] == 2
  assert includes(broken[:err], "❔ torn:")
  assert includes(broken[:line], "| able |")
  empty = door(w, [path_join(dir, "none")])
  assert empty[:status] == 2
  absent = door(w, [path_join(dir, "absent")])
  assert absent[:status] == 2
  assert includes(absent[:err], "there is no #{path_join(dir, "absent")}")
  assert includes(door(merge(w, {here: dir}), ["able"])[:line], "able: 4 of 4")
  assert includes(empty[:err], "no project with a part")
end

test "what is missing is said with the remedy, and a whole project lacks nothing"
  nothing = {
    why: 0,
    what: 0,
    next: 0,
    cases: 0,
    falsifiable: 0,
    probed: 0,
    bare: 0,
    old: 0
  }
  said = missing(nothing, 90)
  assert size(said) == 4
  assert includes(first(said), "no `spec/shiyou`")
  assert every((m) -> includes(m, "➖"), said)
end

test "the door asks for a directory and knows its flags"
  assert door({}, [])[:status] == exit_status(:usage)
  assert door({}, ["--no"])[:status] == exit_status(:usage)
  assert door({}, ["--help"])[:status] == 0
end
