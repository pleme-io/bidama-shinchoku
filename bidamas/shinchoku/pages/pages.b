@moduledoc """
pages (頁) — documentation that code holds: which written pages are owed a look, read from the dates and the watched code in their headers, with an allowance that shrinks every week.

A page opens with a YAML header. It says what kind of page it is, the day it
was last checked against what it describes, and what it watches: files, or a
named piece of a file. A seal is the digest of what was watched on that day,
so a change there shows without a reader. Nothing here asks a model, and no
state is written but the day, the seal and the ledger of what is still owed.

The more a page is held by something that runs, the less it asks of a reader:
a rendered page asks nothing, a page that a check holds asks nothing, a page
that watches is asked when the code moves, and every other one when its days
are over.

    kind_of({keys: {"kind" => "how-to"}}) #=> "howto"
"""

use("bunsho", [:anchor_of])
use("hadome", %i[failures measurement orphans parse receipt_refusal shrunk])
use("hikisuu", [:outcome])
use("junjo", [:sort_stable_by])
use("kansuu", [:maybe])
use("kazu", %i[ceil_div floor_div max min_of])
use("kyohi", [:exit_status])

use(
  "moji",
  %i[
    after_first
    after_last
    before_first
    before_last
    includes
    is_alnum
    is_blank
    is_digit
    lines
    lower
    squish
    strip_prefix
    strip_suffix
    take_chars
    trim
  ]
)

use(
  "retsu",
  %i[
    all_but_last
    count_where
    enumerate
    find_first
    first
    flat_map
    index_of
    is_empty
    last
    reject
    second
    size
  ]
)

use("ronri", [:every])
use("settei", [:merge])
use("shinchoku/genjou", %i[ask errs fake reading? says])
use("shinchoku/rinen", %i[day days_since earlier? host])
use("shinchoku/road", [:table_cell])
use("shuugou", [:unique])

KINDS = %w[tutorial howto reference explanation decision receipt]

DAYS = {
  "tutorial" => 90,
  "howto" => 90,
  "reference" => 90,
  "explanation" => 180
}

RULES = %i[changed dead late due header watch]

BANKED = %i[dead header watch]

LEDGERS = %w[docs/pages.baseline pages.baseline]

PLACES = %w[DIR FILE LEVEL NAME PAGE PATH PKG REPO USER]

AT_ONCE = 10

BARE = %w[
  README.md
  CLAUDE.md
  AGENTS.md
  CONTRIBUTING.md
  SECURITY.md
  CODE_OF_CONDUCT.md
]

PASSED = %w[
  target
  node_modules
  vendor
  result
  dist
  build
  fixtures
  testdata
  skills
  archive
]

@doc """
marked: names as a map, to ask fast whether one is among them.

    known?(marked(["a"]), "a") #=> true
"""
def marked(names)
  zipmap(names, map((_n) -> true, names))
end

def known?(held, name)
  get(held, name) != nil
end

@doc """
header_lines: how many lines the header of a page takes with both its marks, or nil when the page opens with none.

    header_lines(["---", "kind: howto", "---", "# A"]) #=> 3
    header_lines(["# A"]) #=> nil
    header_lines(["---", "never closed"]) #=> nil
"""
def header_lines(ls)
  if not is_empty(ls) and trim(first(ls)) == "---"
    at = find_first((n) -> trim(second(n)) == "---", enumerate(drop(1, ls)))
    if at != nil
      first(at) + 2
    end
  end
end

@doc """
unquoted: a header value without the quotes around it.

    unquoted("\"a: b\"") #=> "a: b"
"""
def unquoted(text)
  t = trim(text)
  if moji::size(t) > 1 and starts_with?(t, "\"") and ends_with?(t, "\"")
    strip_suffix(strip_prefix(t, "\""), "\"")
  else
    t
  end
end

@doc """
header_keys: the keys of a header with their text; the items under a key that stands alone are joined with a comma.

    header_keys(["kind: howto", "watches:", "  - a.rs", "  - b.rs"]) #=> {"kind" => "howto", "watches" => "a.rs, b.rs"}
    header_keys(["# a note: of mine", "kind: howto"]) #=> {"kind" => "howto"}
"""
def header_keys(ls)
  get(
    reduce(
      fn(acc, l)
        if starts_with?(trim(l), "- ") and acc[:last] != nil
          item = unquoted(drop_dash(l))
          was = get(acc[:keys], acc[:last])
          assoc(
            acc,
            :keys,
            assoc(
              acc[:keys],
              acc[:last],
              if was == ""
                item
              else
                "#{was}, #{item}"
              end
            )
          )
        elsif includes(l, ":") and
            not starts_with?(l, " ") and
            not starts_with?(l, "#")
          key = trim(before_first(l, ":"))
          {
            last: key,
            keys: assoc(acc[:keys], key, unquoted(after_first(l, ":")))
          }
        else
          acc
        end
      end,
      {last: nil, keys: {}},
      ls
    ),
    :keys
  )
end

def drop_dash(l)
  strip_prefix(trim(l), "- ")
end

@doc """
listed_in: the names of a header value that holds several, with a comma between them.

    listed_in("[a.rs#one, b.rs]") #=> ["a.rs#one", "b.rs"]
    listed_in(nil) #=> []
"""
def listed_in(text)
  reject(
    is_blank,
    map(
      unquoted,
      split(strip_suffix(strip_prefix(trim(to_s(text)), "["), "]"), ",")
    )
  )
end

@doc """
page_at: a page as its header and its lines.

    page_at("a.md", "---\nkind: howto\n---\n# A")[:keys] #=> {"kind" => "howto"}
    page_at("a.md", "# A")[:keys] #=> nil
"""
def page_at(path, text)
  ls = split(text, line_break)
  n = header_lines(ls)
  {
    path:,
    ls:,
    head: n or 0,
    keys: if n != nil
      header_keys(drop(1, take(n - 1, ls)))
    end
  }
end

def key_of(page, name)
  get(page[:keys] or {}, name)
end

def kind_of(page)
  replace(lower(to_s(key_of(page, "kind"))), "-", "")
end

@doc """
bare?: whether a page is read where a header would be in the way, so that only its names are judged while it says no kind.

    bare?("docs/README.md") #=> true
    bare?("docs/GUIDE.md") #=> false
"""
def bare?(path)
  member?(path_basename(path), BARE)
end

@doc """
rendered?: whether a program writes the page: the Bluefile says so, it names its source, it says so near its top, or the file it is written from stands beside it.
"""
def rendered?(page, files, written)
  top = lower(join(take(page[:head] + 12, page[:ls]), " "))
  key_of(page, "source") != nil or
    known?(written, page[:path]) or
    any?(
      (w) -> includes(top, w),
      [
        "generated by",
        "generated from",
        "rendered from",
        "rendered by",
        "do not edit",
        "written by `shinchoku"
      ]
    ) or
    known?(files, "#{strip_suffix(page[:path], ".md")}.b")
end

@doc """
asks_nothing?: whether a page is a record of its day: a decision, a receipt, or one that says it is history.
"""
def asks_nothing?(page)
  member?(kind_of(page), %w[decision receipt]) or
    starts_with?(lower(to_s(key_of(page, "standing"))), "hist")
end

@doc """
path_like?: whether a piece of code in a text is written as the path of one file: it has a slash and only the letters of a path.

    path_like?("src/a.rs") #=> true
    path_like?("src/*.rs") #=> false
    path_like?("a.rs") #=> false
"""
def path_like?(text)
  includes(text, "/") and
    not includes(text, "//") and
    not any?((p) -> member?(before_first(p, "."), PLACES), split(text, "/")) and
    not includes(text, "..") and
    every((c) -> is_alnum(c) or includes("_-./", c), chars(text))
end

@doc """
place_of: a name in a text as its path and the line or the name after it.

    place_of("src/a.rs:12") #=> {path: "src/a.rs", line: 12}
    place_of("src/a.rs#run") #=> {path: "src/a.rs", name: "run"}
"""
def place_of(text)
  if includes(text, "#")
    {path: before_first(text, "#"), name: after_first(text, "#")}
  else
    at = before_first(after_first(text, ":"), ":")
    at = before_first(at, "-")
    if includes(text, ":") and not is_blank(at) and is_digit(at)
      {path: before_first(text, ":"), line: to_int(at)}
    else
      {path: strip_suffix(text, ":")}
    end
  end
end

@doc """
link_targets: the addresses that the links of a line lead to.

    link_targets("see [a](b.md) and [c](d.md#e \"t\")") #=> ["b.md", "d.md#e"]
"""
def link_targets(line)
  map(
    (p) -> before_first(strip_prefix(before_first(p, ")"), "<"), " "),
    drop(1, split(line, "]("))
  )
end

@doc """
spans: the pieces of code in a line, without those that are the text of a link leading out of the project: the link says where they are.

    spans("`a/b.rs` and [`c/d.rs`](https://e.f/d.rs)") #=> ["a/b.rs"]
"""
def spans(line)
  map(
    second,
    filter(
      (n) -> first(n) % 2 == 1,
      enumerate(split(without_outward(line), "`"))
    )
  )
end

@doc """
without_outward: a line without the links that lead out of the project.

    without_outward("a [`b`](https://c.d) e [f](g.md)") #=> "a  e [f](g.md)"
"""
def without_outward(line)
  parts = split(line, "](http")
  reduce(
    (acc, part) -> "#{before_last(acc, "[")}#{after_first(part, ")")}",
    first(parts),
    drop(1, parts)
  )
end

@doc """
without_spans: a line without its pieces of code, where a link is only shown and leads nowhere.

    without_spans("a `b` c") #=> "a  c"
"""
def without_spans(line)
  join(
    map(second, filter((n) -> first(n) % 2 == 0, enumerate(split(line, "`")))),
    ""
  )
end

@doc """
outside?: whether an address leads out of the project's files.

    outside?("https://a.b") #=> true
    outside?("a.md") #=> false
"""
def outside?(target)
  is_blank(target) or
    any?((m) -> includes(target, m), %w[:// mailto: { $ * ... <])
end

@doc """
fence?: whether a line opens or closes a block of code.

    fence?("  ```blue") #=> true
"""
def fence?(line)
  t = trim(line)
  starts_with?(t, "```") or starts_with?(t, "~~~")
end

@doc """
block_text: the blocks of code of a page as one text.
"""
def block_text(page)
  join(
    last(
      reduce(
        fn(acc, l)
          if fence?(l)
            [not first(acc), last(acc)]
          elsif first(acc)
            [true, append(last(acc), [l])]
          else
            acc
          end
        end,
        [false, []],
        page[:ls]
      )
    ),
    line_break
  )
end

@doc """
ours?: whether a path on a page means a file of this project: on a page that teaches by doing, a path that its own blocks of code name too is a file of the reader.

    ours?({keys: {"kind" => "tutorial"}}, "blue new lib/a.b", "lib/a.b") #=> false
    ours?({keys: {"kind" => "reference"}}, "blue new lib/a.b", "lib/a.b") #=> true
"""
def ours?(page, blocks, text)
  not member?(kind_of(page), %w[tutorial howto]) or not includes(blocks, text)
end

@doc """
begun?: whether the first directory of a path stands at the root of the project, or, for a path with an ending, right below a directory above the page. Only such a path is taken for a file of the project: `and/or` is not one, nor is the package `go/analysis` on a page beside a directory `go`.
"""
def begun?(shop, page, path)
  top = before_first(path, "/")
  known?(shop[:tops], top) or
    unnamed(shop, path) != path or
    includes(after_last(path, "/"), ".") and
      any?((d) -> known?(shop[:dirs], "#{d}/#{top}"), parents(page[:path]))
end

@doc """
names_in: what the text of a page names: each link and each path, with its line. Blocks of code are passed over.
"""
def names_in(shop, page)
  blocks = block_text(page)
  last(
    reduce(
      fn(acc, n)
        line = second(n)
        if fence?(line)
          [not first(acc), last(acc)]
        elsif first(acc) or first(n) < page[:head]
          acc
        else
          at = first(n) + 1
          links = map(
            (t) -> {at:, text: t, link: true},
            reject(outside?, link_targets(without_spans(line)))
          )
          paths = map(
            (t) -> {at:, text: t, link: false},
            filter(
              fn(t)
                path = place_of(t)[:path]
                path_like?(path) and
                  begun?(shop, page, path) and
                  ours?(page, blocks, path)
              end,
              spans(line)
            )
          )
          [false, append(last(acc), links, paths)]
        end
      end,
      [false, []],
      enumerate(page[:ls])
    )
  )
end

@doc """
anchor: the address of a heading on its page, as GitHub and mdBook write it.

    anchor("## The `road`, in brief") #=> "the-road-in-brief"
"""
def anchor(line)
  anchor_of(drop_hashes(trim(line)))
end

def drop_hashes(text)
  if starts_with?(text, "#")
    drop_hashes(strip_prefix(text, "#"))
  else
    text
  end
end

@doc """
anchors_of: the addresses on a page: its headings, and the names that its HTML gives. Only the lines that can hold one are read.
"""
def anchors_of(ls)
  flat_map(
    filter(
      fn(l)
        starts_with?(trim(l), "#") or
          includes(l, "id=\"") or
          includes(l, "name=\"")
      end,
      ls
    ),
    fn(l)
      t = trim(l)
      given = flat_map(
        ["id=\"", "name=\""],
        (mark) -> map((p) -> before_first(p, "\""), drop(1, split(t, mark)))
      )
      if starts_with?(t, "#")
        append([anchor(t)], given)
      else
        given
      end
    end
  )
end

@doc """
steady: a path with its `.` and `..` walked, or nil when it leaves the root.

    steady("docs/a/../b.md") #=> "docs/b.md"
    steady("../b.md") #=> nil
"""
def steady(path)
  walked = reduce(
    fn(acc, p)
      if acc.nil? or p == "" or p == "."
        acc
      elsif p != ".."
        append(acc, [p])
      elsif not is_empty(acc)
        take(size(acc) - 1, acc)
      end
    end,
    [],
    split(path, "/")
  )
  if walked != nil
    join(walked, "/")
  end
end

@doc """
stands?: whether a path of the project is a file or a directory of it.
"""
def stands?(shop, path)
  p = strip_suffix(path, "/")
  p == "" or known?(shop[:files], p) or known?(shop[:dirs], p)
end

def text_at(shop, path)
  (shop[:world].file)(path_join(shop[:root], path))[:text]
end

@doc """
met_at: where a link leads on a page that is read at another place: `:near` when that is nothing of this project, such as a page of a project beside it.
"""
def met_at(shop, page, path)
  walked = steady(
    path_join(path_dirname(shown_at(shop[:served], page[:path])), path)
  )
  if walked != nil
    lies_at(shop[:served], walked) or :near
  end
end

@doc """
base_of: the file a name on a page means, before its dots are walked. A link is read from the page, or from the place where a reader meets the page. A path is read from each directory above the page, from that place, and from the root of the project.
"""
def base_of(shop, page, name, path)
  elsewhere = shown_at(shop[:served], page[:path]) != nil
  if starts_with?(path, "/")
    strip_prefix(path, "/")
  elsif path == ""
    page[:path]
  elsif name[:link] and elsewhere
    met_at(shop, page, path)
  elsif name[:link]
    path_join(path_dirname(page[:path]), path)
  else
    find_first(
      fn(p)
        walked = steady(p)
        walked != nil and stands?(shop, walked)
      end,
      append(
        map((d) -> path_join(d, path), parents(page[:path])),
        reject(
          (x) -> x.nil?,
          if elsewhere
            [lies_at(shop[:served], path)]
          else
            []
          end
        )
      )
    ) or unnamed(shop, path)
  end
end

@doc """
why_dead: why a name on a page leads nowhere, or nil when it leads somewhere, or to a project beside this one.
"""
def why_dead(shop, page, name)
  place = place_of(name[:text])
  base = base_of(shop, page, name, place[:path])
  path = if base != nil and base != :near
    steady(base)
  end
  if base == :near
    nil
  elsif path.nil?
    "leads out of the project"
  elsif not stands?(shop, path)
    "is not there"
  elsif place[:line] != nil
    n = size(lines(text_at(shop, path) or ""))
    if place[:line] > n
      "has #{to_s(n)} lines"
    end
  elsif name[:link] and
      not is_blank(to_s(place[:name])) and
      ends_with?(path, ".md")
    asked = place[:name]
    held = get(shop[:anchors], path) or
      anchors_of(split(text_at(shop, path) or "", line_break))
    if not any?(
      fn(a)
        a == lower(asked) or
          a == asked or
          starts_with?(lower(asked), "#{a}-") and
            is_digit(after_last(asked, "-"))
      end,
      held
    )
      "has no heading ##{asked}"
    end
  end
end

@doc """
indent_of: how many blanks a line begins with.

    indent_of("  a") #=> 2
"""
def indent_of(line)
  moji::size(line) - moji::size(trim(line, {side: :start}))
end

@doc """
defines?: whether a line names a word and looks like the place that makes it.

    defines?("fn run() {", "run") #=> true
    defines?("  run()", "run") #=> false
"""
def defines?(line, name)
  any?(
    (m) -> includes(line, "#{m} #{name}"),
    %w[
      def
      fn
      struct
      enum
      const
      static
      type
      class
      module
      trait
      func
      let
      macro_rules!
      function
      interface
      record
    ]
  ) or any?((m) -> starts_with?(trim(line), "#{name}#{m}"), [":", " =", "="])
end

@doc """
piece: the lines of a text that belong to a name: a heading with its section on a page, else the line that makes the name and all that stands deeper below it. nil when the name is not there.

    piece("def a()\n  1\nend\ndef b()\n  2\nend", "b", false) #=> ["def b()", "  2", "end"]
"""
def piece(text, name, page)
  ls = split(text, line_break)
  if page
    section(ls, name)
  else
    at = find_first((n) -> defines?(second(n), name), enumerate(ls)) or
      find_first((n) -> includes(second(n), name), enumerate(ls))
    if at != nil
      head = second(at)
      append([head], below(drop(first(at) + 1, ls), indent_of(head)))
    end
  end
end

def below(ls, depth)
  end_at = find_first(
    (n) -> not is_blank(second(n)) and indent_of(second(n)) <= depth,
    enumerate(ls)
  )
  if end_at.nil?
    ls
  else
    closer = any?(
      (c) -> starts_with?(trim(second(end_at)), c),
      ["end", "}", ")", "]"]
    )
    take(
      if closer
        first(end_at) + 1
      else
        first(end_at)
      end,
      ls
    )
  end
end

def level_of(line)
  moji::size(trim(line)) - moji::size(drop_hashes(trim(line)))
end

def section(ls, name)
  at = find_first(
    (n) -> starts_with?(trim(second(n)), "#") and anchor(second(n)) == name,
    enumerate(ls)
  )
  if at != nil
    depth = level_of(second(at))
    rest = drop(first(at) + 1, ls)
    end_at = find_first(
      fn(n)
        k = level_of(second(n))
        k > 0 and k <= depth
      end,
      enumerate(rest)
    )
    append(
      [second(at)],
      if end_at.nil?
        rest
      else
        take(first(end_at), rest)
      end
    )
  end
end

@doc """
watched: what a page watches as it stands now: a file, a named piece of it, or the names right below a directory. nil when it is gone. Blanks do not count, so a new layout is no change.
"""
def watched(shop, name)
  place = place_of(name)
  path = strip_suffix(place[:path], "/")
  if known?(shop[:files], path)
    text = text_at(shop, path) or ""
    held = if is_blank(to_s(place[:name]))
      split(text, line_break)
    else
      piece(text, place[:name], ends_with?(path, ".md"))
    end
    if held != nil
      join(reject(is_blank, map(squish, held)), line_break)
    end
  elsif known?(shop[:dirs], path)
    join(
      unique(
        map(
          (f) -> before_first(strip_prefix(f, "#{path}/"), "/"),
          filter((f) -> starts_with?(f, "#{path}/"), shop[:all])
        )
      ),
      line_break
    )
  end
end

@doc """
seal_of: the digest of all that a page watches, short enough to read.
"""
def seal_of(shop, names)
  take_chars(
    blake3_hex(
      join(
        map((n) -> "#{n}#{line_break}#{to_s(watched(shop, n))}", names),
        line_break
      )
    ),
    12
  )
end

def found(rule, line, why)
  {rule:, line:, why:}
end

@doc """
named_check?: whether the file that declares the checks of a project has one of this name.

    named_check?("check(\"docs\", 1)", "docs") #=> true
    named_check?("# the docs", "docs") #=> false
"""
def named_check?(text, name)
  any?((m) -> includes(text, m), ["\"#{name}\"", "#{name} =", "checks.#{name}"])
end

@doc """
written_by: the files that a Bluefile says a program writes: the second word of each `generate`.

    written_by("generate(\"book\", \"docs/BOOK.md\", \"gen/book.b\")") #=> ["docs/BOOK.md"]
    written_by("generate(name)") #=> []
"""
def written_by(text)
  reject(
    (f) -> f.nil?,
    map(
      fn(part)
        words = split(part, "\"")
        if size(words) > 3
          words[3]
        end
      end,
      drop(1, split(text, "generate("))
    )
  )
end

@doc """
header_findings: what is wrong with the header of a page.
"""
def header_findings(shop, page)
  kind = kind_of(page)
  checked = key_of(page, "checked") or key_of(page, "updated")
  held = key_of(page, "held")
  if page[:keys].nil?
    [found(:header, 1, "opens with no header")]
  else
    append(
      if kind == ""
        [found(:header, 1, "does not say its `kind`")]
      elsif not member?(kind, KINDS)
        [
          found(
            :header,
            1,
            "`kind: #{key_of(page, "kind")}` is none of #{join(KINDS, ", ")}"
          )
        ]
      else
        []
      end,
      if held != nil
        if any?((t) -> named_check?(t, held), shop[:checks])
          []
        else
          [found(:dead, 1, "`held: #{held}` is no check of this project")]
        end
      elsif checked.nil? and
          (asks_nothing?(page) or key_of(page, "lists") != nil)
        []
      elsif is_blank(to_s(checked))
        [found(:header, 1, "does not say when it was `checked`")]
      elsif day(checked).nil?
        [found(:header, 1, "`checked: #{checked}` is no day")]
      elsif shop[:today] != "" and earlier?(shop[:today], checked)
        [found(:header, 1, "`checked: #{checked}` has not come yet")]
      else
        []
      end
    )
  end
end

@doc """
watch_findings: what the watched code says about a page: a page that describes something and names nothing to watch, a thing that is gone, a seal that no longer fits.
"""
def watch_findings(shop, page)
  names = listed_in(key_of(page, "watches"))
  gone = filter((n) -> watched(shop, n).nil?, names)
  if is_empty(names)
    if member?(kind_of(page), %w[reference howto]) and
        key_of(page, "lists").nil?
      [found(:watch, 1, "does not say what it `watches`")]
    else
      []
    end
  elsif not is_empty(gone)
    map((n) -> found(:dead, 1, "watches `#{n}`, which is not there"), gone)
  elsif key_of(page, "seal").nil?
    [
      found(
        :changed,
        1,
        "has no seal of what it watches; `shinchoku pages start` gives it that of its day"
      )
    ]
  elsif key_of(page, "seal") != seal_of(shop, names)
    [
      found(
        :changed,
        1,
        "what it watches changed after #{to_s(key_of(page, "checked"))}: #{join(names, ", ")}"
      )
    ]
  else
    []
  end
end

@doc """
entries: what stands right below a directory, by the last piece of a pattern: `DIR/*/` its directories, `DIR/*.END` its files with that end, without a README. nil when the pattern says neither or the directory is not there.
"""
def entries(shop, pattern)
  dir = before_last(strip_suffix(pattern, "/"), "/")
  tail = strip_prefix(pattern, "#{dir}/")
  below = (path) -> path_dirname(path) == dir
  if not known?(shop[:dirs], dir)
    nil
  elsif tail == "*/"
    map(path_basename, filter(below, shop[:folders]))
  elsif starts_with?(tail, "*.")
    reject(
      (f) -> f == "README.md",
      map(
        path_basename,
        filter(
          (f) -> below(f) and ends_with?(f, strip_prefix(tail, "*")),
          shop[:all]
        )
      )
    )
  end
end

@doc """
told_on: the last piece of each name a page gives, in code or as the address of a link: what it can be said to list.

    told_on(page_at("a.md", "the `b/cup` and [pot](c/pot.md#lid)")) #=> ["cup", "pot.md"]
"""
def told_on(page)
  map(
    (t) -> path_basename(strip_suffix(place_of(t)[:path], "/")),
    flat_map(page[:ls], (l) -> append(spans(l), link_targets(l)))
  )
end

@doc """
list_findings: what a page that says it `lists` a directory leaves out.
"""
def list_findings(shop, page)
  told = marked(told_on(page))
  flat_map(
    listed_in(key_of(page, "lists")),
    fn(pattern)
      held = entries(shop, pattern)
      if held.nil?
        [
          found(
            :dead,
            1,
            "`lists: #{pattern}` reads nothing; write `DIR/*/` or `DIR/*.END` of a directory that is there"
          )
        ]
      else
        map(
          (e) -> found(:dead, 1, "lists `#{pattern}` and does not name `#{e}`"),
          reject(
            (e) -> known?(told, e) or e == path_basename(page[:path]),
            held
          )
        )
      end
    end
  )
end

@doc """
until_findings: the sentences that say how long they hold, in the mark `until DAY` of an HTML comment, and whose day is over.
"""
def until_findings(shop, page)
  if shop[:today] == ""
    []
  else
    flat_map(
      enumerate(page[:ls]),
      fn(n)
        line = without_spans(second(n))
        if includes(line, "<!-- until ")
          said = trim(before_first(after_first(line, "<!-- until "), "-->"))
          if day(said).nil?
            [found(:dead, first(n) + 1, "`until #{said}` is no day")]
          elsif earlier?(said, shop[:today])
            [found(:dead, first(n) + 1, "said to hold until #{said}")]
          else
            []
          end
        else
          []
        end
      end
    )
  end
end

@doc """
day_findings: whether the days of a page are over: then it asks for a look. Past twice its days it owes one, unless it watches something: then the seal speaks for it, and its age only asks. Without a day of today nothing is said.
"""
def day_findings(shop, page)
  checked = key_of(page, "checked") or key_of(page, "updated")
  own = key_of(page, "every")
  span = if own != nil and is_digit(own)
    to_int(own)
  else
    get(DAYS, kind_of(page))
  end
  if shop[:today] == "" or span.nil? or day(checked).nil?
    []
  else
    past = days_since(checked, shop[:today])
    if past > span
      [
        found(
          if past > 2 * span and
              key_of(page, "watches").nil? and
              key_of(page, "lists").nil?
            :late
          else
            :due
          end,
          1,
          "was checked #{to_s(past)} days ago and may go #{to_s(span)}"
        )
      ]
    else
      []
    end
  end
end

@doc """
name_findings: the names of a page that lead nowhere, without those its ledger excepts.
"""
def name_findings(shop, page)
  spared = map(
    (x) -> x[:name],
    filter((x) -> x[:page] == page[:path], shop[:excepts])
  )
  flat_map(
    unique(names_in(shop, page)),
    fn(n)
      why = why_dead(shop, page, n)
      if why.nil? or member?(n[:text], spared)
        []
      else
        [found(:dead, n[:at], "`#{n[:text]}` #{why}")]
      end
    end
  )
end

@doc """
excepts_of: what a ledger lets stand: a name on a page that leads nowhere on purpose, and why. Raises when a line gives no reason.

    excepts_of("# except: docs/a.md `b/c.rs` because the reader writes it") #=> [{page: "docs/a.md", name: "b/c.rs", why: "the reader writes it"}]
"""
def excepts_of(text)
  map(
    fn(l)
      why = trim(after_first(l, "because"))
      name = before_first(after_first(l, "`"), "`")
      if is_blank(why) or is_blank(name)
        raise(
          :invalid,
          "a line of the ledger that lets a name stand reads `# except: PAGE \\`NAME\\` because WHY`, not `#{l}`"
        )
      end
      {page: trim(before_first(after_first(l, "# except: "), "`")), name:, why:}
    end,
    filter((l) -> starts_with?(l, "# except: "), split(text, line_break))
  )
end

@doc """
leaves_of: what a ledger leaves out: files whose path begins so are no pages of documentation, and why. Raises when a line gives no reason.

    leaves_of("# leaves: eval/ because they are questions") #=> ["eval/"]
"""
def leaves_of(text)
  map(
    fn(l)
      if is_blank(after_first(l, " because "))
        raise(
          :invalid,
          "a line of the ledger that leaves files out reads `# leaves: PATH because WHY`, not `#{l}`"
        )
      end
      trim(before_first(after_first(l, "# leaves: "), " because "))
    end,
    filter((l) -> starts_with?(l, "# leaves: "), split(text, line_break))
  )
end

@doc """
own_name: how the texts of a project call it, when its ledger says so: a path may begin with that name.

    own_name("# name: tea") #=> "tea"
    own_name("# pays: 1 a week, from 1 on 2027-01-01").nil? #=> true
"""
def own_name(text)
  l = find_first((x) -> starts_with?(x, "# name: "), split(text, line_break))
  if l != nil
    trim(strip_prefix(l, "# name: "))
  end
end

@doc """
unnamed: a path of a text without the name of the project in front, unless a directory of that name stands at its root.

    unnamed({name: "tea", tops: {}}, "tea/src/a.rs") #=> "src/a.rs"
    unnamed({name: "tea", tops: {"tea" => true}}, "tea/src/a.rs") #=> "tea/src/a.rs"
    unnamed({name: nil, tops: {}}, "tea/src/a.rs") #=> "tea/src/a.rs"
"""
def unnamed(shop, path)
  if shop[:name].nil? or known?(shop[:tops], shop[:name])
    path
  else
    strip_prefix(path, "#{shop[:name]}/")
  end
end

@doc """
served_of: where the files of a project are read when another place shows them: each line of the ledger as the path here and the path there. Raises when a line does not name both.

    served_of("# served: docs/book/ at docs/") #=> [{from: "docs/book/", to: "docs/"}]
"""
def served_of(text)
  map(
    fn(l)
      said = strip_prefix(l, "# served: ")
      from = trim(before_first(said, " at "))
      to = trim(after_first(said, " at "))
      if is_blank(from) or is_blank(to)
        raise(
          :invalid,
          "a line of the ledger that says where pages are read is `# served: PATH at PATH`, not `#{l}`"
        )
      end
      {from:, to:}
    end,
    filter((l) -> starts_with?(l, "# served: "), split(text, line_break))
  )
end

@doc """
shown_at: where a reader meets a file of the project, or nil when it is read where it lies.

    shown_at([{from: "docs/book/", to: "docs/"}], "docs/book/a.md") #=> "docs/a.md"
    shown_at([{from: "docs/book/", to: "docs/"}], "src/a.rs").nil? #=> true
"""
def shown_at(served, path)
  s = find_first((x) -> starts_with?(path, x[:from]), served)
  if s != nil
    "#{s[:to]}#{strip_prefix(path, s[:from])}"
  end
end

@doc """
lies_at: the file of the project behind the place where a reader meets it, or nil when that place shows nothing of this project.

    lies_at([{from: "docs/book/", to: "docs/"}], "docs/a.md") #=> "docs/book/a.md"
    lies_at([{from: "docs/book/", to: "docs/"}], "pots/A.md").nil? #=> true
"""
def lies_at(served, path)
  s = find_first((x) -> starts_with?(path, x[:to]), served)
  if s != nil
    "#{s[:from]}#{strip_prefix(path, s[:to])}"
  end
end

@doc """
idle_excepts: the exceptions that spare nothing any more: the page is gone, or the name is, or it leads somewhere again.
"""
def idle_excepts(shop)
  filter(
    fn(x)
      page = find_first((p) -> p[:path] == x[:page], shop[:pages])
      page.nil? or
        not any?(
          (n) -> n[:text] == x[:name] and why_dead(shop, page, n) != nil,
          names_in(shop, page)
        )
    end,
    shop[:excepts]
  )
end

@doc """
findings: all that is owed on a page, the worst first. A rendered page owes nothing here: its source does.
"""
def findings(shop, page)
  if rendered?(page, shop[:files], shop[:written])
    []
  else
    dead = append(
      until_findings(shop, page),
      list_findings(shop, page),
      name_findings(shop, page)
    )
    if asks_nothing?(page)
      header_findings(shop, page)
    elsif kind_of(page) == "" and
        bare?(shown_at(shop[:served], page[:path]) or page[:path])
      dead
    elsif page[:keys] != nil and key_of(page, "held") != nil
      append(header_findings(shop, page), dead)
    elsif page[:keys].nil?
      append(dead, header_findings(shop, page))
    else
      append(
        watch_findings(shop, page),
        dead,
        header_findings(shop, page),
        day_findings(shop, page)
      )
    end
  end
end

@doc """
skipped?: whether a file is no page of ours to hold: another tool's folder, a log of releases, a licence.

    skipped?("vendor/a.md") #=> true
    skipped?("docs/a.md") #=> false
"""
def skipped?(path)
  any?((p) -> member?(p, PASSED) or starts_with?(p, "."), split(path, "/")) or
    any?(
      (w) -> starts_with?(lower(path_basename(path)), w),
      %w[changelog license licence]
    )
end

def told?(page)
  key_of(page, "name") != nil and key_of(page, "description") != nil
end

@doc """
listing: the files of a project by their path from its root: what git keeps, or all that is there when it is no checkout.
"""
def listing(world, root)
  if (world.there)(path_join(root, ".git"))
    said = ask(world, ["git", "-C", root, "ls-files"], "git")
    if reading?(said)
      raise(:unavailable, "#{root}: #{said[:why]}")
    end
    reject(is_blank, split(said, line_break))
  else
    map((f) -> strip_prefix(strip_prefix(f, root), "/"), (world.tree)(root))
  end
end

@doc """
parents: the directories above a file, the nearest last.

    parents("a/b/c.md") #=> ["a", "a/b"]
"""
def parents(path)
  steps = split(path, "/")
  map((n) -> join(take(n, steps), "/"), range(1, size(steps)))
end

@doc """
shop_at: a project as the rules read it: its files, its directories, the texts that name its checks, and its pages.
"""
def shop_at(world, root, today)
  all = sort_stable_by((f) -> f, listing(world, root))
  dirs = unique(flat_map(all, parents))
  shop = {
    world:,
    root:,
    today:,
    all:,
    files: marked(all),
    dirs: marked(dirs),
    folders: dirs,
    tops: marked(reject((d) -> includes(d, "/"), dirs))
  }
  ledger = text_at(shop, ledger_path(shop)) or ""
  left = leaves_of(ledger)
  pages = reject(
    told?,
    map(
      (f) -> page_at(f, text_at(shop, f) or ""),
      filter(
        fn(f)
          ends_with?(f, ".md") and
            not skipped?(f) and
            not any?((l) -> starts_with?(f, l), left)
        end,
        all
      )
    )
  )
  merge(
    shop,
    {
      written: marked(written_by(text_at(shop, "Bluefile") or "")),
      excepts: excepts_of(ledger),
      served: served_of(ledger),
      name: own_name(ledger),
      checks: map(
        (f) -> text_at(shop, f) or "",
        filter((f) -> known?(shop[:files], f), %w[Bluefile flake.nix])
      ),
      pages:,
      anchors: zipmap(
        map((p) -> p[:path], pages),
        map((p) -> anchors_of(p[:ls]), pages)
      )
    }
  )
end

@doc """
owed_in: the pages of a project that owe something, each with what it owes.
"""
def owed_in(shop)
  reject(
    (p) -> is_empty(p[:owes]),
    map((p) -> {path: p[:path], owes: findings(shop, p)}, shop[:pages])
  )
end

@doc """
debt_of: how much is owed in all: one for each finding, but none for a page that is only asked for.

    debt_of([{path: "a.md", owes: [{rule: :dead}, {rule: :due}]}, {path: "b.md", owes: [{rule: :late}]}]) #=> 2
"""
def debt_of(owing)
  reduce(
    (sum, p) -> sum + count_where((o) -> o[:rule] != :due, p[:owes]),
    0,
    owing
  )
end

@doc """
ledger_path: where a project keeps what it still owes.
"""
def ledger_path(shop)
  there = filter((l) -> known?(shop[:files], l), LEDGERS)
  if not is_empty(there)
    first(there)
  elsif known?(shop[:dirs], "docs")
    first(LEDGERS)
  else
    last(LEDGERS)
  end
end

@doc """
terms_of: what a ledger says about paying: how much a week, from how much, since which day. nil when it says nothing.

    terms_of("# pays: 5 a week, from 200 on 2027-01-01") #=> {pays: 5, start: 200, since: "2027-01-01"}
    terms_of("") #=> nil
"""
def terms_of(text)
  line = find_first((l) -> starts_with?(l, "# pays: "), split(text, line_break))
  if line != nil
    w = split(replace(line, ",", ""), " ")
    if size(w) != 9 or
        not is_digit(w[2]) or
        not is_digit(w[6]) or
        day(w[8]).nil?
      raise(
        :invalid,
        "the ledger's line on paying reads `# pays: N a week, from N on YYYY-MM-DD`, not `#{line}`"
      )
    end
    {pays: to_int(w[2]), start: to_int(w[6]), since: w[8]}
  end
end

def terms_line(terms)
  "# pays: #{to_s(terms[:pays])} a week, from #{to_s(terms[:start])} on #{terms[:since]}"
end

@doc """
allowed: how much a project may still owe on a day: what it began with, less what each full week since asks.

    allowed({pays: 5, start: 12, since: "2027-01-01"}, "2027-01-15") #=> 2
    allowed({pays: 5, start: 12, since: "2027-01-01"}, "2027-03-01") #=> 0
"""
def allowed(terms, today)
  weeks = max(0, floor_div(days_since(terms[:since], today), 7))
  max(0, terms[:start] - terms[:pays] * weeks)
end

@doc """
measures: what is owed by page under one rule, as the ratchet reads it.
"""
def measures(owing, rule)
  reject(
    (m) -> m[:size] == 0,
    map(
      fn(p)
        measurement(p[:path], count_where((o) -> o[:rule] == rule, p[:owes]))
      end,
      owing
    )
  )
end

@doc """
told_of: what pages owe under one rule, each with its place.

    told_of([{path: "a.md", owes: [{rule: :dead, line: 7, why: "is gone"}]}], :dead) #=> ["❌ a.md:7 is gone"]
    told_of([{path: "a.md", owes: [{rule: :dead, line: 7, why: "is gone"}]}], :late) #=> []
"""
def told_of(owing, rule)
  flat_map(
    owing,
    fn(p)
      map(
        (o) -> "❌ #{p[:path]}:#{to_s(o[:line])} #{o[:why]}",
        filter((o) -> o[:rule] == rule, p[:owes])
      )
    end
  )
end

@doc """
refusals: all that stops a change: a page that owes more than its ledger says, a page whose watched code moved, a payment that is not written down, and a debt above what is allowed today.
"""
def refusals(shop, owing, ledger)
  rows = parse(ledger)
  terms = terms_of(ledger)
  debt = debt_of(owing)
  more = flat_map(
    BANKED,
    fn(rule)
      map(
        (f) -> hadome_key(last(f), rule),
        failures(rows, to_s(rule), measures(owing, rule))
      )
    end
  )
  grown = flat_map(
    unique(more),
    (k) -> told_of(filter((p) -> p[:path] == last(k), owing), first(k))
  )
  moved = flat_map(
    owing,
    fn(p)
      map(
        fn(o)
          "❌ #{p[:path]} #{o[:why]}; read it against the change, then: shinchoku pages checked #{p[:path]}"
        end,
        filter((o) -> o[:rule] == :changed, p[:owes])
      )
    end
  )
  paid = flat_map(
    BANKED,
    fn(rule)
      held = measures(owing, rule)
      append(
        orphans(rows, to_s(rule), map((m) -> m[:key], held)),
        map((m) -> m[:key], shrunk(rows, to_s(rule), held))
      )
    end
  )
  append(
    moved,
    grown,
    map(
      fn(x)
        "❌ the ledger lets `#{x[:name]}` stand on #{x[:page]} and it needs no leave any more: take the line out"
      end,
      idle_excepts(shop)
    ),
    if is_empty(paid)
      []
    else
      [
        "❌ #{to_s(size(unique(paid)))} pages owe less than the ledger says; write it down: shinchoku pages record"
      ]
    end,
    if shop[:today] == ""
      []
    elsif terms.nil?
      told_of(owing, :late)
    elsif debt <= allowed(terms, shop[:today])
      []
    else
      [
        "❌ #{to_s(debt)} are owed and #{to_s(allowed(terms, shop[:today]))} are allowed on #{shop[:today]}; the next one: shinchoku pages next"
      ]
    end
  )
end

def hadome_key(text, rule)
  [rule, before_first(after_first(text, "#{to_s(rule)}: "), " measures ")]
end

@doc """
next_of: the page to look at next: one whose watched code moved, then one with dead names, then one whose days are long over, then one whose days are over, then one without a header, then one that watches nothing; the one that owes most first.

    next_of([{path: "b.md", owes: [{rule: :due}]}, {path: "a.md", owes: [{rule: :dead}]}])[:path] #=> "a.md"
    next_of([]) #=> nil
"""
def next_of(owing)
  rank = (p) -> min_of(map((o) -> index_of(RULES, o[:rule]), p[:owes]))
  if not is_empty(owing)
    first(sort_stable_by(rank, sort_stable_by((p) -> -size(p[:owes]), owing)))
  end
end

@doc """
advice: what to do about a page that owes something, one line for each thing.
"""
def advice(page)
  does = {
    changed: "read the page against the change; correct it or leave it; then `shinchoku pages checked #{page[:path]}`",
    dead: "name what is there now, or take the name out",
    late: "read the page against what it describes; then `shinchoku pages checked #{page[:path]}`",
    due: "read the page against what it describes; then `shinchoku pages checked #{page[:path]}`",
    header: "give it `kind`, and `shinchoku pages checked #{page[:path]}` writes the rest",
    watch: "name what it describes: `shinchoku pages checked #{page[:path]} --watch FILE#NAME`"
  }
  append(
    ["#{page[:path]} owes #{to_s(size(page[:owes]))}"],
    map((o) -> "  #{to_s(o[:line])}: #{o[:why]}", take(20, page[:owes])),
    if size(page[:owes]) > 20
      ["  and #{to_s(size(page[:owes]) - 20)} more"]
    else
      []
    end,
    map((r) -> "  → #{get(does, r)}", unique(map((o) -> o[:rule], page[:owes])))
  )
end

@doc """
standing: a project in one line: how many pages, how much is owed, how much may be, and what each week asks.
"""
def standing(shop, owing, ledger)
  terms = terms_of(ledger)
  debt = debt_of(owing)
  said = "#{path_basename(shop[:root])}: #{to_s(size(shop[:pages]))} pages, #{to_s(debt)} owed on #{to_s(size(owing))}"
  if terms.nil?
    "#{said}; no ledger yet"
  elsif shop[:today] == ""
    "#{said}; pays #{to_s(terms[:pays])} a week, no day to judge by"
  else
    may = allowed(terms, shop[:today])
    "#{said}, #{to_s(may)} allowed today, #{to_s(terms[:pays])} less each week"
  end
end

@doc """
check: the verdict that stops a change, or the line that says how the project stands.
"""
def check(shop)
  owing = owed_in(shop)
  ledger = text_at(shop, ledger_path(shop)) or ""
  broken = refusals(shop, owing, ledger)
  said = standing(shop, owing, ledger)
  if is_empty(broken)
    {status: 0, line: "✅ #{said}"}
  else
    {
      status: 1,
      line: join(
        append(
          take(60, broken),
          if size(broken) > 60
            ["… and #{to_s(size(broken) - 60)} more"]
          else
            []
          end,
          ["❌ #{said}"]
        ),
        line_break
      )
    }
  end
end

@doc """
each_debt: every thing owed on a line of its own: where, which rule, what; a tab between them.

    each_debt([{path: "a.md", owes: [{rule: :dead, line: 3, why: "`b` is not there"}]}]) #=> "a.md:3\tdead\t`b` is not there"
"""
def each_debt(owing)
  join(
    flat_map(
      owing,
      fn(p)
        map(
          (o) -> "#{p[:path]}:#{to_s(o[:line])}\t#{to_s(o[:rule])}\t#{o[:why]}",
          p[:owes]
        )
      end
    ),
    line_break
  )
end

@doc """
debts: each page that owes something, with how much of what, the most first.
"""
def debts(shop)
  owing = owed_in(shop)
  {
    status: 0,
    line: join(
      append(
        [
          "| page | owes | #{join(map(to_s, RULES), " | ")} |",
          "|---|---|---|---|---|---|---|---|"
        ],
        map(
          fn(p)
            counts = map(
              (r) -> to_s(count_where((o) -> o[:rule] == r, p[:owes])),
              RULES
            )
            "| #{p[:path]} | #{to_s(size(p[:owes]))} | #{join(counts, " | ")} |"
          end,
          sort_stable_by((p) -> -size(p[:owes]), owing)
        ),
        [standing(shop, owing, text_at(shop, ledger_path(shop)) or "")]
      ),
      line_break
    )
  }
end

@doc """
ledger_text: the ledger as it stands after a payment: its notes, its terms, and a row for each page and rule that still owes.

    ledger_text("# leaves: a.md because it is theirs", [], nil, "") #=> "# leaves: a.md because it is theirs\n"
"""
def ledger_text(old, owing, terms, receipt)
  notes = reject(
    (l) -> starts_with?(l, "# pays: "),
    filter((l) -> starts_with?(l, "#"), split(old, line_break))
  )
  join(
    append(
      if terms.nil?
        []
      else
        [terms_line(terms)]
      end,
      notes,
      if is_blank(receipt)
        []
      else
        ["# receipt: #{receipt}"]
      end,
      flat_map(
        BANKED,
        fn(rule)
          map(
            (m) -> "#{to_s(rule)}: #{m[:key]} #{to_s(m[:size])}",
            sort_stable_by((m) -> m[:key], measures(owing, rule))
          )
        end
      ),
      [""]
    ),
    line_break
  )
end

@doc """
record: writes down what is owed now. Less is always written; more needs a receipt, `KIND: WHY` in the words of hadome. The first ledger sets how much each week asks: `--pays`, else a twelfth of what is owed.
"""
def record(shop, opts)
  owing = owed_in(shop)
  path = ledger_path(shop)
  old = text_at(shop, path) or ""
  rows = parse(old)
  was = terms_of(old)
  debt = debt_of(owing)
  more = flat_map(
    BANKED,
    (rule) -> failures(rows, to_s(rule), measures(owing, rule))
  )
  bad = receipt_refusal(
    if is_blank(opts[:receipt])
      nil
    else
      opts[:receipt]
    end
  )
  if bad != nil
    {status: 1, err: last(bad)}
  elsif not is_empty(more) and is_blank(opts[:receipt])
    {
      status: 1,
      err: join(
        append(
          map((f) -> "❌ #{last(f)}", take(20, more)),
          ["more is owed than the ledger says; pay it, or give the reason: --receipt \"KIND: WHY\""]
        ),
        line_break
      )
    }
  else
    terms = if was != nil and opts[:pays] == 0 and is_blank(opts[:receipt])
      was
    else
      {
        pays: if opts[:pays] > 0
          opts[:pays]
        elsif was != nil
          was[:pays]
        else
          max(1, ceil_div(debt, 12))
        end,
        start: debt,
        since: shop[:today]
      }
    end
    (get(
      shop,
      :world
    ).write)(
      path_join(shop[:root], path),
      ledger_text(old, owing, terms, opts[:receipt])
    )
    {
      status: 0,
      line: "written: #{path}: #{to_s(debt)} owed, #{to_s(terms[:pays])} less each week"
    }
  end
end

@doc """
with_keys: a page's text with header keys set to new values, in their place when they stand there, else at the end of the header. A page without a header gets one.

    with_keys("---\nkind: howto\n---\n# A", [["checked", "2027-01-01"]]) #=> "---\nkind: howto\nchecked: 2027-01-01\n---\n# A"
"""
def with_keys(text, pairs)
  ls = split(text, line_break)
  n = header_lines(ls)
  if n.nil?
    with_keys(join(append(["---", "---", ""], ls), line_break), pairs)
  else
    kept = reject(
      (l) -> any?((p) -> starts_with?(l, "#{first(p)}:"), pairs),
      without_items(drop(1, take(n - 1, ls)), map(first, pairs))
    )
    join(
      append(
        ["---"],
        kept,
        map((p) -> "#{first(p)}: #{second(p)}", pairs),
        ["---"],
        drop(n, ls)
      ),
      line_break
    )
  end
end

@doc """
without_items: header lines without the items that stand under the given keys.

    without_items(["watches:", "  - a", "kind: howto"], ["watches"]) #=> ["watches:", "kind: howto"]
    without_items(["tags:", "  - a"], ["watches"]) #=> ["tags:", "  - a"]
"""
def without_items(ls, names)
  last(
    reduce(
      fn(acc, l)
        if starts_with?(trim(l), "- ")
          if first(acc)
            acc
          else
            [false, append(last(acc), [l])]
          end
        else
          [any?((k) -> starts_with?(l, "#{k}:"), names), append(last(acc), [l])]
        end
      end,
      [false, []],
      ls
    )
  )
end

@doc """
checked: says that somebody read the pages today and that they hold: writes the day and the seal of what they watch. A page that names something dead is refused, for it does not hold. What was paid is written in the ledger.
"""
def checked(shop, opts)
  if size(opts[:pages]) > AT_ONCE
    raise(
      :invalid,
      "#{to_s(size(opts[:pages]))} pages at once is more than anybody reads; at most #{to_s(AT_ONCE)}"
    )
  end
  done = map((f) -> checked_one(shop, f, opts), opts[:pages])
  bad = filter((d) -> d[:bad], done)
  after = shop_at(shop[:world], shop[:root], shop[:today])
  old = text_at(after, ledger_path(after)) or ""
  if old != ""
    record(assoc(after, :pages, after[:pages]), {receipt: "", pays: 0})
  end
  {
    status: if is_empty(bad)
      0
    else
      1
    end,
    line: join(map((d) -> d[:line], done), line_break)
  }
end

@doc """
checked_one: one page read today: its new header written, or why it is refused.
"""
def checked_one(shop, file, opts)
  path = steady(strip_prefix(strip_prefix(file, shop[:root]), "/"))
  text = text_at(shop, path)
  if text.nil?
    {bad: true, line: "❌ #{file} is not there"}
  else
    page = page_at(path, text)
    names = if is_blank(opts[:watch])
      listed_in(key_of(page, "watches"))
    else
      listed_in(opts[:watch])
    end
    kind = if is_blank(opts[:kind])
      kind_of(page)
    else
      opts[:kind]
    end
    gone = filter((n) -> watched(shop, n).nil?, names)
    dead = filter(
      (o) -> o[:rule] == :dead and not includes(o[:why], "watches `"),
      findings(shop, page)
    )
    if not member?(kind, KINDS)
      {
        bad: true,
        line: "❌ #{path} does not say what kind of page it is: --kind #{join(KINDS, "|")}"
      }
    elsif not is_empty(gone)
      {
        bad: true,
        line: "❌ #{path} cannot watch #{join(gone, ", ")}: it is not there"
      }
    elsif not is_empty(dead)
      {
        bad: true,
        line: join(
          append(
            ["❌ #{path} does not hold:"],
            map((o) -> "  #{to_s(o[:line])}: #{o[:why]}", take(20, dead))
          ),
          line_break
        )
      }
    else
      pairs = append(
        if kind_of(page) == kind
          []
        else
          [["kind", kind]]
        end,
        if is_empty(names)
          []
        else
          [["watches", join(names, ", ")]]
        end,
        [["checked", shop[:today]]],
        if is_empty(names)
          []
        else
          [["seal", seal_of(shop, names)]]
        end
      )
      (shop[:world].write)(path_join(shop[:root], path), with_keys(text, pairs))
      {bad: false, line: "✅ #{path} checked #{shop[:today]}"}
    end
  end
end

@doc """
homes: the files of a project that end as a dead name does, for a name whose file moved. A directory is not looked for.

    homes({all: ["docs/A.md", "b/A.md", "c.md"]}, "old/A.md") #=> ["docs/A.md", "b/A.md"]
    homes({all: ["a/src"]}, "old/src") #=> []
"""
def homes(shop, text)
  base = path_basename(place_of(text)[:path])
  if includes(base, ".")
    filter((f) -> path_basename(f) == base, shop[:all])
  else
    []
  end
end

@doc """
toward: the way from a page to a file, as a link writes it.

    toward("docs/a/b.md", "docs/c.md") #=> "../c.md"
    toward("docs/a.md", "docs/c.md") #=> "c.md"
"""
def toward(from, to)
  here = all_but_last(split(from, "/"))
  there = all_but_last(split(to, "/"))
  same = size(take_while_same(here, there))
  join(
    append(
      map((_s) -> "..", drop(same, here)),
      drop(same, there),
      [path_basename(to)]
    ),
    "/"
  )
end

def take_while_same(xs, ys)
  if is_empty(xs) or is_empty(ys) or first(xs) != first(ys)
    []
  else
    append([first(xs)], take_while_same(drop(1, xs), drop(1, ys)))
  end
end

@doc """
near: the project beside this one that holds a path, as {name, url, tree}, when exactly one of those whose directory begins with `beside` does.
"""
def near(shop, beside, path)
  if beside == "" or path.nil?
    nil
  else
    has = filter((d) -> (shop[:world].there)(path_join(d, path)), shop[:beside])
    if size(has) == 1
      said = ask(
        shop[:world],
        ["git", "-C", first(has), "remote", "get-url", "origin"],
        "git"
      )
      if not reading?(said)
        {
          url: web_address(trim(said)),
          kind: if includes(path_basename(path), ".")
            "blob"
          else
            "tree"
          end
        }
      end
    end
  end
end

@doc """
web_address: where a repository is read, from the address git fetches it by.

    web_address("git@github.com:me/tea.git") #=> "https://github.com/me/tea"
    web_address("https://github.com/me/tea") #=> "https://github.com/me/tea"
"""
def web_address(remote)
  bare = strip_suffix(remote, ".git")
  if starts_with?(bare, "git@")
    "https://#{replace(strip_prefix(bare, "git@"), ":", "/")}"
  else
    replace(bare, "ssh://git@", "https://")
  end
end

@doc """
move_of: how a dead name is written as it is now, as the text to change and the text to put: the one file of the project that ends so, else the one project beside it that holds the path. nil when code cannot tell.
"""
def move_of(shop, page, n, beside)
  was = place_of(n[:text])[:path]
  to = homes(shop, n[:text])
  from = shown_at(shop[:served], page[:path])
  goal = if size(to) == 1 and from != nil
    shown_at(shop[:served], first(to))
  elsif size(to) == 1
    first(to)
  end
  if size(to) == 1
    if n[:link] and goal.nil?
      nil
    elsif n[:link]
      ["](#{was}", "](#{toward(from or page[:path], goal)}"]
    else
      ["`#{was}", "`#{first(to)}"]
    end
  else
    path = if n[:link]
      steady(path_join(path_dirname(page[:path]), was))
    else
      steady(was)
    end
    there = near(shop, beside, path)
    if there != nil
      address = "#{there[:url]}/#{there[:kind]}/main/#{path}"
      if n[:link]
        ["](#{n[:text]})", "](#{address})"]
      elsif includes(page[:ls][n[:at] - 1], "[`#{n[:text]}`](")
        nil
      else
        ["`#{n[:text]}`", "[`#{n[:text]}`](#{address})"]
      end
    end
  end
end

@doc """
mended: a page's text with each name that moved written as it is now, and how many were.
"""
def mended(shop, page, beside)
  moves = reject(
    (m) -> second(m).nil?,
    map(
      (n) -> [n[:at] - 1, move_of(shop, page, n, beside)],
      filter(
        (n) -> why_dead(shop, page, n) == "is not there",
        names_in(shop, page)
      )
    )
  )
  {
    count: size(moves),
    text: join(
      map(
        fn(n)
          reduce(
            (l, m) -> replace(l, first(m), second(m)),
            second(n),
            unique(map(second, filter((m) -> first(m) == first(n), moves)))
          )
        end,
        enumerate(page[:ls])
      ),
      line_break
    )
  }
end

@doc """
ours_to_mend: the pages that a person writes and that say something of today.
"""
def ours_to_mend(shop)
  reject(
    (p) -> rendered?(p, shop[:files], shop[:written]) or asks_nothing?(p),
    shop[:pages]
  )
end

@doc """
mend: what code can repair without a reader: names that moved to one new place, here or, with `beside`, in a project next to this one.
"""
def mend(shop, beside)
  dir = path_dirname("#{beside}x")
  wide = assoc(
    shop,
    :beside,
    if beside == ""
      []
    else
      filter(
        (d) -> starts_with?(d, beside) and (shop[:world].main)(d),
        map((n) -> path_join(dir, path_basename(n)), (shop[:world].names)(dir))
      )
    end
  )
  done = filter(
    (d) -> d[:count] > 0,
    map(
      (p) -> merge(mended(wide, p, beside), {path: p[:path]}),
      ours_to_mend(shop)
    )
  )
  map(
    (d) -> (shop[:world].write)(path_join(shop[:root], d[:path]), d[:text]),
    done
  )
  {
    status: 0,
    line: join(
      append(
        map((d) -> "#{d[:path]}: #{to_s(d[:count])} names", done),
        [
          "✅ #{to_s(reduce((n, d) -> n + d[:count], 0, done))} names lead to their new place on #{to_s(size(done))} pages"
        ]
      ),
      line_break
    )
  }
end

@doc """
written_on: the last day on which a tenth of a page or more changed at once, read from git's own count of lines, or nil when git does not know the page. A small repair or a sweep over all pages is no reading.

    written_on("@2026-03-02\n\n1\t1\ta.md\n@2026-02-01\n\n40\t0\ta.md", 40) #=> "2026-02-01"
"""
def written_on(log, lines_now)
  get(
    reduce(
      fn(acc, l)
        w = split(l, tab)
        if starts_with?(l, "@")
          {day: strip_prefix(l, "@"), on: acc[:on]}
        elsif acc[:on].nil? and
            size(w) > 2 and
            is_digit(w[0]) and
            is_digit(w[1]) and
            (to_int(w[0]) + to_int(w[1])) * 10 >= lines_now
          assoc(acc, :on, acc[:day])
        else
          acc
        end
      end,
      {day: nil, on: nil},
      split(log, line_break)
    ),
    :on
  )
end

def tab()
  "\t"
end

def git_says(shop, words)
  said = ask(shop[:world], append(["git", "-C", shop[:root]], words), "git")
  if not reading?(said)
    said
  end
end

@doc """
then_of: a project as git kept it at the end of a day, or nil when git knows no such day.
"""
def then_of(shop, day)
  rev = trim(
    to_s(git_says(shop, ["rev-list", "-1", "--until=#{day} 23:59:59", "HEAD"]))
  )
  if rev != ""
    all = reject(
      is_blank,
      split(
        to_s(git_says(shop, ["ls-tree", "-r", "--name-only", rev])),
        line_break
      )
    )
    merge(
      shop,
      {
        all:,
        files: marked(all),
        dirs: marked(unique(flat_map(all, parents))),
        world: merge(
          shop[:world],
          {
            file: fn(path)
              inside = strip_prefix(strip_prefix(path, shop[:root]), "/")
              {text: git_says(shop, ["show", "#{rev}:#{inside}"])}
            end
          }
        )
      }
    )
  end
end

@doc """
begun: a page with the day git knows, when it says none, and with the seal of what it watched on its day, when it has none: {text, day, seal, moved}. What moved since then is owed at once, for nobody has read the page against it.
"""
def begun(shop, page)
  day = key_of(page, "checked") or
    key_of(page, "updated") or
    written_on(
      to_s(
        git_says(
          shop,
          ["log", "--follow", "--format=@%as", "--numstat", "--", page[:path]]
        )
      ),
      size(page[:ls])
    )
  names = listed_in(key_of(page, "watches"))
  was = if day != nil and not is_empty(names) and key_of(page, "seal").nil?
    then_of(shop, day)
  end
  seal = if was != nil
    seal_of(was, names)
  end
  dated = key_of(page, "checked").nil? and
    key_of(page, "updated").nil? and
    day != nil
  {
    text: with_keys(
      join(page[:ls], line_break),
      append(
        if dated
          [["checked", day]]
        else
          []
        end,
        if seal != nil
          [["seal", seal]]
        else
          []
        end
      )
    ),
    day: dated,
    seal: seal != nil,
    moved: seal != nil and seal != seal_of(shop, names)
  }
end

@doc """
start: gives every page that has a kind and no day the day it was last written for a good part, and every page that watches something and has no seal the seal of its own day. It claims no reading.
"""
def start(shop)
  asked = filter(
    fn(p)
      p[:keys] != nil and
        member?(kind_of(p), KINDS) and
        key_of(p, "held").nil? and
        (
          key_of(p, "checked").nil? and key_of(p, "updated").nil? or
          key_of(p, "watches") != nil and key_of(p, "seal").nil?
        )
    end,
    ours_to_mend(shop)
  )
  done = map((p) -> merge(begun(shop, p), {path: p[:path]}), asked)
  map(
    (d) -> (shop[:world].write)(path_join(shop[:root], d[:path]), d[:text]),
    filter((d) -> d[:day] or d[:seal], done)
  )
  moved = filter((d) -> d[:moved], done)
  {
    status: 0,
    line: join(
      append(
        map(
          (d) -> "🔴 #{d[:path]} what it watches changed since its day",
          moved
        ),
        [
          "✅ #{to_s(count_where((d) -> d[:day], done))} of #{to_s(size(done))} pages got the day git knows, #{to_s(count_where((d) -> d[:seal], done))} the seal of their day"
        ]
      ),
      line_break
    )
  }
end

@doc """
fleet: many projects in one table, the one furthest past its allowance first; exit 1 when one is past it. Only a project with a ledger is measured; with `all`, every one.
"""
def fleet(world, dir, today, all)
  held = fn(root)
    any?((l) -> (world.file)(path_join(root, l))[:text] != nil, LEDGERS)
  end
  roots = filter(
    (d) -> (world.main)(d),
    map((n) -> path_join(dir, path_basename(n)), (world.names)(dir))
  )
  free = if all
    []
  else
    reject(held, roots)
  end
  rows = map(
    fn(root)
      begin
        shop = shop_at(world, root, today)
        ledger = text_at(shop, ledger_path(shop)) or ""
        owing = owed_in(shop)
        terms = terms_of(ledger)
        may = if terms != nil
          allowed(terms, today)
        end
        {
          name: path_basename(root),
          pages: size(shop[:pages]),
          debt: debt_of(owing),
          may:,
          pays: if terms != nil
            terms[:pays]
          end,
          past: if may.nil?
            0
          else
            max(0, debt_of(owing) - may)
          end
        }
      rescue e
        {name: path_basename(root), broken: squish(e.message)}
      end
    end,
    if all
      roots
    else
      filter(held, roots)
    end
  )
  read = reject((r) -> r[:broken] != nil or r[:pages] == 0, rows)
  broken = filter((r) -> r[:broken] != nil, rows)
  sorted = sort_stable_by(
    (r) -> -r[:past],
    sort_stable_by((r) -> -r[:debt], read)
  )
  {
    status: if any?((r) -> r[:past] > 0, read)
      1
    elsif not is_empty(broken)
      2
    else
      0
    end,
    line: join(
      append(
        [
          "| project | pages | owed | allowed | a week | |",
          "|---|---|---|---|---|---|"
        ],
        map(
          fn(r)
            mark = if r[:may].nil?
              "➖ no ledger"
            elsif r[:past] > 0
              "❌ #{to_s(r[:past])} past"
            else
              "✅"
            end
            "| #{table_cell(r[:name], 60)} | #{to_s(r[:pages])} | #{to_s(r[:debt])} | #{shown(r[:may])} | #{shown(r[:pays])} | #{mark} |"
          end,
          sorted
        ),
        map((r) -> "❔ #{r[:name]}: #{r[:broken]}", broken),
        if is_empty(free)
          []
        else
          ["➖ #{to_s(size(free))} without a ledger; `--all` measures them"]
        end
      ),
      line_break
    )
  }
end

def shown(n)
  maybe(n, "➖", to_s)
end

@doc """
verb_line: the words each verb takes, or nil for another verb.

    verb_line("walk") #=> nil
"""
def verb_line(verb)
  root = {
    dir: {default: ".", about: "the project"},
    today: {
      default: "",
      about: "the day to judge by, YYYY-MM-DD; `none` judges no day"
    }
  }
  get(
    {
      "check" => {
        name: "shinchoku pages check",
        about: "refuse a change that leaves the pages worse than the ledger allows, exit 1",
        flags: root
      },
      "debts" => {
        name: "shinchoku pages debts",
        about: "every page that owes something, the most first",
        flags: merge(
          root,
          {
            lines: {
              default: false,
              about: "each thing that is owed on a line of its own"
            }
          }
        )
      },
      "next" => {
        name: "shinchoku pages next",
        about: "the one page to look at now, and what to do",
        flags: root
      },
      "checked" => {
        name: "shinchoku pages checked",
        about: "say that you read the pages today and that they hold",
        flags: merge(
          root,
          {
            watch: {
              default: "",
              about: "what the page describes: FILE or FILE#NAME, with a comma between them"
            },
            kind: {default: "", about: "what kind of page it is"}
          }
        ),
        positional: [
          {
            name: :pages,
            many: true,
            about: "pages, by their path in the project"
          }
        ]
      },
      "mend" => {
        name: "shinchoku pages mend",
        about: "write names that moved to one new place as they are now",
        flags: merge(
          root,
          {
            beside: {
              default: "",
              about: "look in the projects whose directory begins so too"
            }
          }
        )
      },
      "start" => {
        name: "shinchoku pages start",
        about: "give pages without a day the day git knows, and pages without a seal the seal of their day",
        flags: root
      },
      "record" => {
        name: "shinchoku pages record",
        about: "write down what is owed now; less is free, more needs a reason",
        flags: merge(
          root,
          {
            pays: {default: 0, about: "how much less each week asks"},
            receipt: {default: "", about: "why more is owed, `KIND: WHY`"}
          }
        )
      },
      "fleet" => {
        name: "shinchoku pages fleet",
        about: "every project with a ledger under a directory, the furthest behind first, exit 1 when one is past what it may owe",
        flags: merge(
          root,
          {
            all: {
              default: false,
              about: "measure the projects without a ledger too"
            }
          }
        )
      }
    },
    verb
  )
end

def usage()
  join_lines(
    [
      "usage: shinchoku pages check [--dir DIR] [--today DAY]",
      "       shinchoku pages next [--dir DIR]",
      "       shinchoku pages checked PAGE... [--watch FILE#NAME,...] [--kind KIND] [--dir DIR]",
      "       shinchoku pages mend [--beside PATH] [--dir DIR]",
      "       shinchoku pages start [--dir DIR]",
      "       shinchoku pages record [--pays N] [--receipt \"KIND: WHY\"] [--dir DIR]",
      "       shinchoku pages debts [--lines] [--dir DIR]",
      "       shinchoku pages fleet [--all] [--dir DIR]"
    ]
  )
end

@doc """
answer: a verb's answer for the project at `--dir`.
"""
def answer(world, verb, opts)
  root = if starts_with?(opts[:dir], "/")
    strip_suffix(opts[:dir], "/")
  else
    strip_suffix(path_join(world.here, opts[:dir]), "/.")
  end
  today = if opts[:today] == "none"
    ""
  elsif is_blank(opts[:today])
    world.today
  elsif day(opts[:today]).nil?
    raise(:invalid, "`--today #{opts[:today]}` is no day")
  else
    opts[:today]
  end
  if verb == "fleet"
    fleet(world, root, today, opts[:all])
  else
    shop = shop_at(world, root, today)
    if verb == "debts" and opts[:lines]
      {status: 0, line: each_debt(owed_in(shop))}
    elsif verb == "debts"
      debts(shop)
    elsif verb == "next"
      page = next_of(owed_in(shop))
      if page.nil?
        {status: 0, line: "✅ no page of #{path_basename(root)} owes anything"}
      else
        {status: 0, line: join(advice(page), line_break)}
      end
    elsif verb == "checked"
      checked(shop, opts)
    elsif verb == "mend"
      mend(shop, opts[:beside])
    elsif verb == "start"
      start(shop)
    elsif verb == "record"
      record(shop, opts)
    else
      check(shop)
    end
  end
end

@doc """
door: `shinchoku pages` with its words, answered as {status, line, err}.

    get(door({}, []), :status) #=> 64
"""
def door(world, args)
  line = if not is_empty(args)
    verb_line(first(args))
  end
  if line.nil?
    {status: exit_status(:usage), err: usage}
  else
    o = outcome(drop(1, args), line)
    if o[:kind] == :usage
      {status: o[:status], err: o[:text]}
    elsif o[:kind] != :run
      {status: 0, line: o[:text]}
    elsif first(args) == "checked" and is_empty(o[:opts][:pages])
      {status: exit_status(:usage), err: usage}
    else
      begin
        answer(world, first(args), o[:opts])
      rescue e
        {status: 2, err: "shinchoku pages #{first(args)}: #{squish(e.message)}"}
      end
    end
  end
end

@doc """
shelf: a project held in memory: files by path, whose writes are kept, on a fixed day.
"""
def shelf(files)
  held = cell(files)
  {
    held:,
    here: "/work",
    today: "2027-03-01",
    there: (_p) -> false,
    main: (_d) -> true,
    names: (_d) -> ["tea"],
    tree: fn(root)
      map((e) -> "#{root}/#{first(e)}", map_entries(cell_get(held)))
    end,
    file: fn(path)
      {text: get(cell_get(held), strip_prefix(path, "/work/tea/"))}
    end,
    write: fn(path, text)
      cell_put(
        held,
        assoc(cell_get(held), strip_prefix(path, "/work/tea/"), text)
      )
    end
  }
end

def on_pages(world, args)
  door(world, append(args, %w[--dir tea]))
end

def good_page()
  unlines(
    [
      "---",
      "kind: explanation",
      "checked: 2027-02-20",
      "---",
      "# Tea",
      "",
      "Poured by `src/pour.rs`, see [cups](CUPS.md#the-blue-cup) and [all](CUPS.md)."
    ]
  )
end

def cups_page()
  unlines(
    [
      "---",
      "kind: decision",
      "---",
      "# Cups",
      "",
      "## The `blue` cup",
      "",
      "Once at `src/gone.rs`."
    ]
  )
end

def tea(more)
  shelf(
    merge(
      {
        "docs/TEA.md" => good_page,
        "docs/CUPS.md" => cups_page,
        "src/pour.rs" => unlines(
          ["fn pour() {", "  hot();", "}", "", "fn wash() {", "  cold();", "}"]
        ),
        "Bluefile" => "check(\"docs\")"
      },
      more
    )
  )
end

def handbook(ledger, page)
  {
    "docs/book/GUIDE.md" => unlines(
      [
        "---",
        "kind: explanation",
        "checked: 2027-02-20",
        "---",
        "# Guide",
        "",
        page
      ]
    ),
    "docs/book/BOWLS.md" => cups_page,
    "docs/HOUSE.md" => unlines(["---", "kind: decision", "---", "# House"]),
    "pages.baseline" => unlines(ledger)
  }
end

def book_ledger()
  ["# served: docs/book/ at docs/", "# served: docs/HOUSE.md at rooms/HOUSE.md"]
end

test "a page that is published elsewhere is read from the place where a reader meets it"
  r = on_pages(
    tea(
      handbook(
        book_ledger,
        "See [bowls](BOWLS.md#the-blue-cup), [the house](../rooms/HOUSE.md), `docs/BOWLS.md` and [a neighbour](../pots/TEA.md)."
      )
    ),
    ["check"]
  )
  assert r[:status] == 0
end

test "a published page that names a missing page of its own folder still owes it"
  r = on_pages(
    tea(handbook(book_ledger, "See [none](NONE.md) and `docs/NONE.md`.")),
    %w[debts --lines]
  )
  assert includes(r[:line], "`NONE.md` is not there")
  assert includes(r[:line], "`docs/NONE.md` is not there")
end

test "without the line of the ledger the same page is read from where its file lies"
  r = on_pages(
    tea(handbook([], "See [the house](../../HOUSE.md).")),
    %w[debts --lines]
  )
  assert includes(r[:line], "`../../HOUSE.md` is not there")
end

test "a link that climbs above every place where pages are read leads out"
  r = on_pages(
    tea(handbook(book_ledger, "See [it](../../x.md).")),
    %w[debts --lines]
  )
  assert includes(r[:line], "`../../x.md` leads out of the project")
end

test "mend writes a link of a published page as its reader follows it, and leaves one whose file no reader meets"
  w = tea(
    handbook(
      book_ledger,
      "See [bowls](old/BOWLS.md), [the house](old/HOUSE.md) and [pour](old/pour.rs)."
    )
  )
  r = on_pages(w, ["mend"])
  assert r[:status] == 0
  assert includes(
    cell_get(w[:held])["docs/book/GUIDE.md"],
    "See [bowls](BOWLS.md), [the house](../rooms/HOUSE.md) and [pour](old/pour.rs)."
  )
end

test "a page that is read as a CLAUDE.md needs no header, whatever its file is called"
  files = {
    "docs/tea-CLAUDE.md" => "# Tea",
    "pages.baseline" => "# served: docs/tea-CLAUDE.md at CLAUDE.md"
  }
  assert on_pages(tea(files), ["check"])[:status] == 0
  assert on_pages(tea(dissoc(files, "pages.baseline")), ["check"])[:status] == 1
end

test "a name that may go without a header is held like any page once it says its kind"
  says = (text) -> on_pages(tea({"docs/SECURITY.md" => text}), ["check"])
  assert says("# Who may pour")[:status] == 0
  held = says(
    unlines(
      ["---", "kind: reference", "checked: 2027-02-01", "---", "# Who may pour"]
    )
  )
  assert held[:status] == 1
  assert contains?(
    held[:line],
    "docs/SECURITY.md:1 does not say what it `watches`"
  )
end

test "without a ledger nothing may be late, and the page that is late is named"
  old = unlines(
    ["---", "kind: explanation", "checked: 2025-01-01", "---", "# Why"]
  )
  r = on_pages(tea({"docs/WHY.md" => old}), ["check"])
  assert r[:status] == 1
  assert contains?(r[:line], "❌ docs/WHY.md:1 was checked 789 days ago")
end

test "a line that serves a page must say where"
  r = on_pages(tea(handbook(["# served: docs/book/"], "Nothing.")), ["check"])
  assert r[:status] != 0
  assert includes(r[:err], "# served: PATH at PATH")
end

test "a project whose pages hold is green and says what it has"
  r = on_pages(tea({}), ["check"])
  assert r[:status] == 0
  assert r[:line] == "✅ tea: 2 pages, 0 owed on 0; no ledger yet"
end

test "a name that leads nowhere is told with its line, and a page that records a day is left alone"
  w = tea(
    {
      "docs/TEA.md" => replace(
        replace(good_page, "src/pour.rs", "src/brew.rs"),
        "the-blue-cup",
        "the-red-cup"
      )
    }
  )
  r = on_pages(w, ["check"])
  assert r[:status] == 1
  assert contains?(r[:line], "❌ docs/TEA.md:7 `src/brew.rs` is not there")
  assert contains?(
    r[:line],
    "`CUPS.md#the-red-cup` has no heading #the-red-cup"
  )
  assert not contains?(r[:line], "gone.rs")
end

test "a checkout is read as git keeps it, and a page read today gets its day and its seal on disk", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  dir = temp_dir("pages")
  root = path_join(dir, "tea")
  map(
    fn(f)
      path = path_join(root, first(f))
      mkdir_p(path_dirname(path))
      write_file(path, second(f))
    end,
    [
      ["docs/TEA.md", good_page],
      ["docs/CUPS.md", cups_page],
      ["src/pour.rs", "fn pour() {}"],
      ["draft/NOTE.md", "see `src/none.rs`"]
    ]
  )
  exec_within(20000, "git", "-C", root, "init", "-q")
  exec_within(20000, "git", "-C", root, "add", "docs", "src")
  w = merge(host, {today: "2027-03-01", here: dir})
  assert on_pages(w, ["check"])[:line] ==
    "✅ tea: 2 pages, 0 owed on 0; no ledger yet"
  r = on_pages(w, ["checked", "docs/TEA.md", "--watch", "src/pour.rs#pour"])
  assert r == {status: 0, line: "✅ docs/TEA.md checked 2027-03-01"}
  assert contains?(
    read_file(path_join(root, "docs/TEA.md")),
    "watches: src/pour.rs#pour"
  )
  write_file(path_join(root, "src/pour.rs"), "fn pour() { cold() }")
  assert on_pages(w, ["check"])[:status] == 1
end

test "a page that watches code is asked when that piece moves, and not when its neighbour or its layout does"
  w = tea({})
  assert on_pages(
    w,
    ["checked", "docs/TEA.md", "--watch", "src/pour.rs#pour"]
  ) == {status: 0, line: "✅ docs/TEA.md checked 2027-03-01"}
  assert on_pages(w, ["check"])[:status] == 0
  was = (w.file)("/work/tea/src/pour.rs")[:text]
  (w.write)("/work/tea/src/pour.rs", replace(was, "cold()", "icy()"))
  assert on_pages(w, ["check"])[:status] == 0
  (w.write)("/work/tea/src/pour.rs", replace(was, "  hot();", "      hot();"))
  assert on_pages(w, ["check"])[:status] == 0
  (w.write)("/work/tea/src/pour.rs", replace(was, "hot()", "warm()"))
  r = on_pages(w, ["check"])
  assert r[:status] == 1
  assert contains?(
    r[:line],
    "❌ docs/TEA.md what it watches changed after 2027-03-01: src/pour.rs#pour"
  )
  assert contains?(r[:line], "shinchoku pages checked docs/TEA.md")
  on_pages(w, %w[checked docs/TEA.md])
  assert on_pages(w, ["check"])[:status] == 0
end

test "a page that lists a directory names all that stands right below it"
  owed = fn(lists, body)
    head = ["---", "kind: reference", "checked: 2027-02-20", "lists: #{lists}"]
    w = tea(
      {
        "docs/MENU.md" => unlines(append(head, ["---", body])),
        "docs/README.md" => "# Docs",
        "kit/cup/a.rs" => "",
        "kit/pot/lid/a.rs" => ""
      }
    )
    map(
      (l) -> after_last(l, tab),
      filter(
        (l) -> contains?(l, "MENU"),
        split(on_pages(w, %w[debts --lines])[:line], line_break)
      )
    )
  end
  assert owed("docs/*.md", "[tea](TEA.md) and `docs/CUPS.md`") == []
  assert owed("docs/*.md", "[tea](TEA.md) and CUPS.md in words") ==
    ["lists `docs/*.md` and does not name `CUPS.md`"]
  assert owed("kit/*/", "`kit/cup` and `pot/`") == []
  assert owed("kit/*/", "`lid`") ==
    [
      "lists `kit/*/` and does not name `cup`",
      "lists `kit/*/` and does not name `pot`"
    ]
  assert owed("kit/*/, kit/pot/*/", "`cup`, `pot`") ==
    ["lists `kit/pot/*/` and does not name `lid`"]
  nothing = fn(p)
    "`lists: #{p}` reads nothing; write `DIR/*/` or `DIR/*.END` of a directory that is there"
  end
  assert owed("cups/*/", "") == [nothing("cups/*/")]
  assert owed("docs/", "") == [nothing("docs/")]
  assert owed("*/", "") == [nothing("*/")]
end

test "a page that only lists needs no day, for code holds it; one that lists nothing does"
  held = fn(head)
    get(
      on_pages(
        tea(
          {
            "docs/MENU.md" => unlines(
              append(
                ["---", "kind: reference"],
                head,
                ["---", "`TEA.md`, `CUPS.md`"]
              )
            )
          }
        ),
        %w[debts --lines]
      ),
      :line
    )
  end
  assert not contains?(held(["lists: docs/*.md"]), "MENU")
  assert contains?(
    held(["lists: docs/*.md", "checked: 2026-01-01"]),
    "docs/MENU.md:1\tdue\t"
  )
  assert contains?(
    held(["watches: src/pour.rs"]),
    "docs/MENU.md:1\theader\tdoes not say when it was `checked`"
  )
end

test "a page that watches what is gone, or nothing, or has no day or no kind, says so"
  broken = fn(head)
    on_pages(tea({"docs/TEA.md" => "#{head}# Tea"}), %w[debts --lines])[:line]
  end
  assert broken("") == "docs/TEA.md:1\theader\topens with no header"
  assert broken(unlines(["---", "checked: 2027-02-20", "---"])) ==
    "docs/TEA.md:1\theader\tdoes not say its `kind`"
  assert contains?(
    broken(unlines(["---", "kind: poem", "checked: 2027-02-20", "---"])),
    "`kind: poem` is none of tutorial"
  )
  assert broken(unlines(["---", "kind: explanation", "---"])) ==
    "docs/TEA.md:1\theader\tdoes not say when it was `checked`"
  assert broken(
    unlines(["---", "kind: explanation", "checked: 2027-02-31", "---"])
  ) == "docs/TEA.md:1\theader\t`checked: 2027-02-31` is no day"
  assert broken(
    unlines(["---", "kind: explanation", "checked: 2027-04-01", "---"])
  ) == "docs/TEA.md:1\theader\t`checked: 2027-04-01` has not come yet"
  assert broken(
    unlines(["---", "kind: reference", "checked: 2027-02-20", "---"])
  ) == "docs/TEA.md:1\twatch\tdoes not say what it `watches`"
  assert broken(
    unlines(
      [
        "---",
        "kind: reference",
        "checked: 2027-02-20",
        "watches: src/pour.rs#brew",
        "---"
      ]
    )
  ) == "docs/TEA.md:1\tdead\twatches `src/pour.rs#brew`, which is not there"
  assert broken(unlines(["---", "kind: howto", "held: docs", "---"])) == ""
  assert broken(unlines(["---", "kind: howto", "held: cups", "---"])) ==
    "docs/TEA.md:1\tdead\t`held: cups` is no check of this project"
end

test "a page whose days are over is asked for and stops nobody; past twice its days it owes one"
  at = fn(on)
    tea(
      {
        "docs/TEA.md" => replace(good_page, "2027-02-20", on),
        "docs/pages.baseline" => unlines(
          ["# pays: 1 a week, from 0 on 2027-02-01"]
        )
      }
    )
  end
  assert on_pages(at("2026-10-01"), ["check"])[:line] ==
    "✅ tea: 2 pages, 0 owed on 0, 0 allowed today, 1 less each week"
  asked = on_pages(at("2026-08-30"), ["check"])
  assert asked[:status] == 0
  assert contains?(
    on_pages(at("2026-08-30"), ["next"])[:line],
    "was checked 183 days ago and may go 180"
  )
  late = on_pages(at("2026-03-01"), ["check"])
  assert late[:status] == 1
  assert contains?(
    late[:line],
    "❌ 1 are owed and 0 are allowed on 2027-03-01; the next one: shinchoku pages next"
  )
  assert on_pages(at("2026-03-01"), %w[check --today none])[:status] == 0
  assert on_pages(at("2026-03-01"), %w[check --today 2026-04-01])[:status] == 0
end

test "a page that watches what has not moved only asks, however old; one that watches nothing owes a look"
  w = tea(
    {
      "docs/TEA.md" => replace(
        good_page,
        "checked: 2027-02-20",
        join_lines(["checked: 2027-02-20", "watches: src/pour.rs"])
      ),
      "docs/pages.baseline" => unlines(
        ["# pays: 1 a week, from 0 on 2027-02-01"]
      )
    }
  )
  assert on_pages(w, %w[checked docs/TEA.md])[:status] == 0
  later = on_pages(w, %w[check --today 2029-03-01])
  assert later[:status] == 0
  assert contains?(
    on_pages(w, %w[debts --lines --today 2029-03-01])[:line],
    "docs/TEA.md:1\tdue\twas checked"
  )
end

def two_dead()
  {
    "docs/TEA.md" => unlines(
      [
        "---",
        "kind: explanation",
        "checked: 2027-02-20",
        "---",
        "# Tea",
        "`src/a.rs`, `src/b.rs`"
      ]
    )
  }
end

def ledger_of(w)
  (w.file)("/work/tea/docs/pages.baseline")[:text]
end

test "what is owed is written down once, a payment has to be written, and more needs a reason"
  w = tea(two_dead)
  assert on_pages(w, ["check"])[:status] == 1
  assert on_pages(w, ["record"])[:status] == 1
  r = on_pages(
    w,
    ["record", "--receipt", "first-measure: as found", "--pays", "1"]
  )
  assert r ==
    {status: 0, line: "written: docs/pages.baseline: 2 owed, 1 less each week"}
  assert ledger_of(w) ==
    unlines(
      [
        "# pays: 1 a week, from 2 on 2027-03-01",
        "# receipt: first-measure: as found",
        "dead: docs/TEA.md 2"
      ]
    )
  assert on_pages(w, ["check"])[:status] == 0
  was = (w.file)("/work/tea/docs/TEA.md")[:text]
  (w.write)("/work/tea/docs/TEA.md", unlines(["#{was}`src/c.rs`"]))
  more = on_pages(w, ["check"])
  assert more[:status] == 1
  assert contains?(more[:line], "❌ docs/TEA.md:7 `src/c.rs` is not there")
  refused_ = on_pages(w, ["record"])
  assert refused_[:status] == 1
  assert contains?(refused_[:err], "give the reason")
  assert on_pages(w, %w[record --receipt because])[:status] == 1
  (w.write)("/work/tea/docs/TEA.md", replace(was, "`src/a.rs`, ", ""))
  paid = on_pages(w, ["check"])
  assert paid[:status] == 1
  assert contains?(paid[:line], "1 pages owe less than the ledger says")
  assert on_pages(w, ["record"])[:status] == 0
  assert contains?(ledger_of(w), "# pays: 1 a week, from 2 on 2027-03-01")
  assert contains?(ledger_of(w), "dead: docs/TEA.md 1")
  assert on_pages(w, ["check"])[:status] == 0
end

test "what may be owed falls by itself with the weeks"
  w = tea(two_dead)
  on_pages(w, ["record", "--receipt", "first-measure: as found", "--pays", "1"])
  on = (d) -> on_pages(w, ["check", "--today", d])
  assert on("2027-03-07")[:status] == 0
  assert on("2027-03-08")[:status] == 1
  assert contains?(
    on("2027-03-08")[:line],
    "❌ 2 are owed and 1 are allowed on 2027-03-08"
  )
end

test "a name may stand with a reason, the leave ends with its need, and a folder that is no documentation is left out"
  rows = fn(extra)
    merge(
      two_dead,
      {"docs/pages.baseline" => extra, "eval/a.md" => "`src/none.rs`"}
    )
  end
  spared = tea(
    rows(
      unlines(
        [
          "# leaves: eval/ because these are questions",
          "# except: docs/TEA.md `src/a.rs` because the reader writes it",
          "# except: docs/TEA.md `src/b.rs` because the reader writes it"
        ]
      )
    )
  )
  assert on_pages(spared, ["check"])[:status] == 0
  (spared.write)("/work/tea/src/b.rs", "x")
  idle = on_pages(spared, ["check"])
  assert idle[:status] == 1
  assert contains?(idle[:line], "lets `src/b.rs` stand on docs/TEA.md")
  assert get(
    on_pages(tea(rows(unlines(["# leaves: eval/"]))), ["check"]),
    :status
  ) == 2
  assert get(
    on_pages(tea(rows(unlines(["# except: docs/TEA.md `a`"]))), ["check"]),
    :status
  ) == 2
  assert on_pages(tea(rows(unlines(["# pays: some"]))), ["check"])[:status] == 2
end

test "a sentence can say how long it holds"
  w = tea(
    {
      "docs/TEA.md" => unlines(
        [
          "#{good_page}Green tea only. <!-- until 2027-03-10 -->",
          "No milk. <!-- until spring -->"
        ]
      )
    }
  )
  assert on_pages(w, %w[debts --lines])[:line] ==
    "docs/TEA.md:9\tdead\t`until spring` is no day"
  assert contains?(
    on_pages(w, %w[debts --lines --today 2027-03-11])[:line],
    "docs/TEA.md:8\tdead\tsaid to hold until 2027-03-10"
  )
end

test "nobody says of eleven pages at once that they hold, nor of one that names what is gone"
  many = on_pages(
    tea({}),
    append(["checked"], map((n) -> "docs/#{to_s(n)}.md", range(0, 11)))
  )
  assert many[:status] == 2
  assert contains?(many[:err], "more than anybody reads")
  w = tea(two_dead)
  r = on_pages(w, %w[checked docs/TEA.md])
  assert r[:status] == 1
  assert contains?(r[:line], "❌ docs/TEA.md does not hold:")
  assert contains?(r[:line], "6: `src/a.rs` is not there")
  assert on_pages(w, %w[checked docs/NONE.md])[:status] == 1
  assert contains?(
    on_pages(tea({}), %w[checked docs/TEA.md --watch src/none.rs])[:line],
    "cannot watch src/none.rs"
  )
  assert contains?(
    on_pages(tea({"docs/NEW.md" => "# New"}), %w[checked docs/NEW.md])[:line],
    "does not say what kind of page it is"
  )
  fresh = tea({"docs/NEW.md" => "# New"})
  on_pages(fresh, %w[checked docs/NEW.md --kind explanation])
  assert (fresh.file)("/work/tea/docs/NEW.md")[:text] ==
    join_lines(
      ["---", "kind: explanation", "checked: 2027-03-01", "---", "", "# New"]
    )
end

test "a name that moved is written as it is now: here, or in the one project beside this one that holds it"
  w = tea(
    {
      "docs/TEA.md" => unlines(
        [
          "---",
          "kind: explanation",
          "checked: 2027-02-20",
          "---",
          "# Tea",
          "`src/old/pour.rs`, `src/far.rs`, `src/lost.rs`, [cups](old/CUPS.md), [far](../src/far.rs)"
        ]
      )
    }
  )
  beside = merge(
    w,
    {
      names: (_d) -> %w[/work/tea-set /work/tea-tin /work/other],
      there: (p) -> p == "/work/tea-set/src/far.rs",
      run: fake(
        [["remote get-url origin", [says("git@github.com:me/tea-set.git")]]]
      ).run
    }
  )
  r = on_pages(beside, %w[mend --beside /work/tea-])
  assert r[:status] == 0
  assert contains?(r[:line], "docs/TEA.md: 4 names")
  assert (w.file)("/work/tea/docs/TEA.md")[:text] ==
    unlines(
      [
        "---",
        "kind: explanation",
        "checked: 2027-02-20",
        "---",
        "# Tea",
        "`src/pour.rs`, [`src/far.rs`](https://github.com/me/tea-set/blob/main/src/far.rs), `src/lost.rs`, [cups](CUPS.md), [far](https://github.com/me/tea-set/blob/main/src/far.rs)"
      ]
    )
  assert contains?(on_pages(beside, ["mend"])[:line], "✅ 0 names")
end

test "what moved to the project beside is linked there, a directory as a tree, and a name that is a link already stays"
  w = tea(
    {
      "docs/TEA.md" => unlines(
        [
          "---",
          "kind: explanation",
          "checked: 2027-02-20",
          "---",
          "# Tea",
          "`src/kiln/`, [`src/far.rs`](CUPS.md)"
        ]
      )
    }
  )
  beside = merge(
    w,
    {
      names: (_d) -> ["/work/tea-set"],
      there: fn(p)
        member?(p, %w[/work/tea-set/src/kiln /work/tea-set/src/far.rs])
      end,
      run: fake(
        [["remote get-url origin", [says("git@github.com:me/tea-set.git")]]]
      ).run
    }
  )
  assert contains?(
    on_pages(beside, %w[mend --beside /work/tea-])[:line],
    "docs/TEA.md: 1 names"
  )
  assert contains?(
    (w.file)("/work/tea/docs/TEA.md")[:text],
    "[`src/kiln/`](https://github.com/me/tea-set/tree/main/src/kiln), [`src/far.rs`](CUPS.md)"
  )
end

test "a receipt keeps the pace the ledger had, and a project is named by its whole path too"
  w = tea(two_dead)
  on_pages(w, ["record", "--receipt", "first-measure: as found", "--pays", "2"])
  assert contains?(
    get(
      door(
        w,
        [
          "record",
          "--receipt",
          "first-measure: counted again",
          "--dir",
          "/work/tea"
        ]
      ),
      :line
    ),
    "2 owed, 2 less each week"
  )
end

test "a project whose git knows no such day has no past"
  w = merge(tea({}), {run: fake([["rev-list", [says("")]]]).run})
  assert then_of(shop_at(w, "/work/tea", "2027-03-01"), "1999-01-01").nil?
end

test "a page without a day gets the one git knows, and a page a check holds or a program writes is left alone"
  w = tea(
    {
      "docs/TEA.md" => unlines(["---", "kind: explanation", "---", "# Tea"]),
      "docs/HELD.md" => unlines(
        ["---", "kind: howto", "held: docs", "---", "# Held"]
      ),
      "docs/BOOK.md" => unlines(["# Book", "`src/none.rs`"]),
      "Bluefile" => join_lines(
        [
          "check(\"docs\")",
          "generate(\"book\", \"docs/BOOK.md\", \"gen/book.b\")"
        ]
      )
    }
  )
  known = merge(
    w,
    {
      run: fake(
        [
          [
            "log --follow",
            [
              says(
                unlines(
                  [
                    "@2027-02-25",
                    "",
                    "1\t0\tdocs/TEA.md",
                    "@2026-12-24",
                    "",
                    "4\t0\tdocs/TEA.md"
                  ]
                )
              )
            ]
          ]
        ]
      ).run
    }
  )
  assert on_pages(known, ["start"])[:line] ==
    "✅ 1 of 1 pages got the day git knows, 0 the seal of their day"
  assert contains?(
    (w.file)("/work/tea/docs/TEA.md")[:text],
    "checked: 2027-02-25"
  )
  assert on_pages(known, ["check"])[:status] == 0
end

test "many projects are one table, the furthest past what it may owe first"
  w = tea(two_dead)
  on_pages(w, ["record", "--receipt", "first-measure: as found", "--pays", "1"])
  calm = door(w, %w[fleet --dir .])
  assert calm[:status] == 0
  assert contains?(calm[:line], "| tea | 2 | 2 | 2 | 1 | ✅ |")
  behind = door(w, %w[fleet --dir . --today 2027-03-16])
  assert behind[:status] == 1
  assert contains?(behind[:line], "| tea | 2 | 2 | 0 | 1 | ❌ 2 past |")
end

test "a ledger written before there was a docs directory is still the ledger"
  first_ = tea(two_dead)
  on_pages(first_, ["record", "--receipt", "first-measure: as found"])
  w = tea(merge(two_dead, {"pages.baseline" => ledger_of(first_)}))
  assert on_pages(w, ["check"])[:status] == 0
  assert contains?(on_pages(w, ["record"])[:line], "written: pages.baseline")
  assert ledger_of(w).nil?
end

test "a project without a ledger is counted, and measured only when asked"
  w = tea(two_dead)
  few = door(w, %w[fleet --dir .])
  assert few[:status] == 0
  assert not contains?(few[:line], "| tea |")
  assert contains?(few[:line], "➖ 1 without a ledger; `--all` measures them")
  every = door(w, %w[fleet --all --dir .])
  assert every[:status] == 0
  assert contains?(every[:line], "| tea | 2 | 2 |")
  assert contains?(every[:line], "➖ no ledger")
  assert not contains?(every[:line], "without a ledger")
end

def noted(body)
  unlines(
    ["---", "kind: explanation", "checked: 2027-02-20", "---", "# Tea", body]
  )
end

test "a heading is found under the address GitHub gives it, its signs dropped"
  at = fn(name)
    get(
      on_pages(
        tea(
          {
            "docs/TEA.md" => noted("[x](#{name})"),
            "README.md" => join_lines(
              ["# Top", "## Part I — The *Frame* → now", "## 漢 · é"]
            )
          }
        ),
        %w[debts --lines]
      ),
      :line
    )
  end
  assert at("/README.md#part-i--the-frame--now") == ""
  assert at("/README.md#漢--é") == ""
  assert contains?(at("/README.md#part-i-—-the-frame-→-now"), "has no heading")
end

test "a mark that is only shown, as code, says nothing about the page"
  said = fn(line)
    on_pages(tea({"docs/TEA.md" => noted(line)}), %w[debts --lines])[:line]
  end
  assert said("write `<!-- until DAY -->` after it") == ""
  assert said("write `<!-- until 2020-01-01 -->` after it") == ""
  assert contains?(
    said("it holds `now` <!-- until 2020-01-01 -->"),
    "said to hold until 2020-01-01"
  )
end

test "the headings of a page are read once, and those of a page that nobody judges when a link asks"
  made = unlines(
    ["---", "name: brew", "description: how to brew", "---", "# Here"]
  )
  w = tea(
    {
      "docs/TEA.md" => noted("[a](MADE.md#here) [b](MADE.md#gone)"),
      "docs/MADE.md" => made
    }
  )
  shop = shop_at(w, "/work/tea", "2026-02-01")
  assert shop[:anchors]["docs/TEA.md"] != nil
  assert shop[:anchors]["docs/MADE.md"].nil?
  owed = on_pages(w, %w[debts --lines])[:line]
  assert contains?(owed, "has no heading #gone")
  assert not contains?(owed, "has no heading #here")
end

test "each way a name can lead nowhere is told, and each way it can lead somewhere is not"
  says_ = fn(body)
    get(
      on_pages(
        tea(
          {
            "docs/TEA.md" => noted(body),
            "README.md" => join_lines(["# Top", "## Part"])
          }
        ),
        %w[debts --lines]
      ),
      :line
    )
  end
  assert says_("[out](../../x.md)") ==
    "docs/TEA.md:6\tdead\t`../../x.md` leads out of the project"
  assert says_("[top](/README.md#part), [here](#tea), [dir](../src/), `docs/`") ==
    ""
  assert says_("[here](#milk)") ==
    "docs/TEA.md:6\tdead\t`#milk` has no heading #milk"
  assert says_("`src/pour.rs:7`, `src/pour.rs:3-5`") == ""
  assert says_("`src/pour.rs:9`") ==
    "docs/TEA.md:6\tdead\t`src/pour.rs:9` has 7 lines"
  assert says_(
    join_lines(
      [
        "```",
        "`src/none.rs`",
        "[x](none.md)",
        "```",
        "~~~",
        "`src/none.rs`",
        "~~~"
      ]
    )
  ) == ""
  assert says_("[web](https://a.b/c.md), [mail](mailto:a@b.c), `src/*.rs`, `src/NAME.rs`, and/or") ==
    ""
  assert says_("`[x](none.md)`") == ""
  assert says_("`src/none.rs#pour`") ==
    "docs/TEA.md:6\tdead\t`src/none.rs#pour` is not there"
end

test "a path in the text is found from the root and from each directory above its page"
  owed = get(
    on_pages(
      tea(
        {
          "charts/tea/values.yaml" => "a: 1",
          "charts/tea/examples/green.yaml" => "a: 1",
          "charts/examples/black.yaml" => "a: 1",
          "charts/tea/docs/USE.md" => noted(
            join_lines(
              [
                "`examples/green.yaml`, `charts/tea/values.yaml`, `src/pour.rs`",
                "`examples/black.yaml`, `and/or`, `examples/cups`",
                "`tea/values.yaml`",
                "`examples/white.yaml`, `charts/examples/green.yaml`",
                "[green](examples/green.yaml)"
              ]
            )
          )
        }
      ),
      %w[debts --lines]
    ),
    :line
  )
  assert filter((l) -> includes(l, "USE.md"), lines(owed)) ==
    [
      "charts/tea/docs/USE.md:9\tdead\t`examples/white.yaml` is not there",
      "charts/tea/docs/USE.md:9\tdead\t`charts/examples/green.yaml` is not there",
      "charts/tea/docs/USE.md:10\tdead\t`examples/green.yaml` is not there"
    ]
end

test "a path may begin with the name the ledger gives the project, and is then held like any other"
  says_ = fn(ledger)
    get(
      on_pages(
        tea(
          {
            "docs/TEA.md" => noted("`shop/src/pour.rs`, `shop/src/none.rs`, `inn/src/none.rs`"),
            "docs/pages.baseline" => ledger
          }
        ),
        %w[debts --lines]
      ),
      :line
    )
  end
  assert says_("# name: shop") ==
    "docs/TEA.md:6\tdead\t`shop/src/none.rs` is not there"
  assert says_("") == ""
end

test "a heading that stands twice, or carries a name of its own, can be led to"
  w = tea(
    {
      "docs/TEA.md" => noted(
        join_lines(
          [
            "[second](#pour-1), [named](#old), [raw](CUPS.md#the-blue-cup)",
            "## Pour",
            "## Pour",
            "<a id=\"old\"></a>"
          ]
        )
      )
    }
  )
  assert on_pages(w, %w[debts --lines])[:line] == ""
end

test "a page of the front door is judged by its names alone, and one that says it is history by nothing"
  w = tea(
    {
      "README.md" => unlines(["# Top", "`src/none.rs`"]),
      "docs/OLD.md" => unlines(
        [
          "---",
          "kind: explanation",
          "standing: historical",
          "---",
          "`src/none.rs`"
        ]
      ),
      "docs/tool/SKILL.md" => unlines(
        ["---", "name: tool", "description: does", "---", "`src/none.rs`"]
      ),
      "vendor/x/A.md" => "`src/none.rs`",
      "CHANGELOG.md" => "`src/none.rs`"
    }
  )
  assert on_pages(w, %w[debts --lines])[:line] ==
    "README.md:2\tdead\t`src/none.rs` is not there"
end

test "a page may watch a chapter of another page, a whole file, or what a directory holds"
  w = tea(
    {
      "docs/CUPS.md" => unlines(
        [
          "---",
          "kind: decision",
          "---",
          "# Cups",
          "## The blue cup",
          "one",
          "### Rim",
          "two",
          "## Red",
          "three"
        ]
      ),
      "src/more/a.rs" => "x"
    }
  )
  put_ = (path, text) -> (w.write)("/work/tea/#{path}", text)
  cups = (w.file)("/work/tea/docs/CUPS.md")[:text]
  calm = () -> on_pages(w, ["check"])[:status] == 0
  on_pages(
    w,
    ["checked", "docs/TEA.md", "--watch", "docs/CUPS.md#the-blue-cup"]
  )
  assert calm()
  put_("docs/CUPS.md", replace(cups, "three", "3"))
  assert calm()
  put_("docs/CUPS.md", replace(cups, "two", "2"))
  assert not calm()
  on_pages(w, ["checked", "docs/TEA.md", "--watch", "docs/CUPS.md#red"])
  assert calm()
  put_("docs/CUPS.md", replace(cups, "three", "3"))
  assert not calm()
  on_pages(w, %w[checked docs/TEA.md --watch src/])
  assert calm()
  put_("src/more/b.rs", "y")
  assert calm()
  put_("src/less/b.rs", "y")
  assert not calm()
  on_pages(w, %w[checked docs/TEA.md --watch src/])
  put_("src/new.rs", "y")
  assert not calm()
  on_pages(w, ["checked", "docs/TEA.md", "--watch", "src/new.rs, docs/CUPS.md"])
  assert calm()
  put_("src/new.rs", "z")
  assert not calm()
  assert contains?(
    get(
      on_pages(w, ["checked", "docs/TEA.md", "--watch", "docs/CUPS.md#green"]),
      :line
    ),
    "cannot watch docs/CUPS.md#green"
  )
end

test "the list of watched things may stand one below the other, and a new list takes its place"
  w = tea(
    {
      "docs/TEA.md" => unlines(
        [
          "---",
          "kind: reference",
          "watches:",
          "  - src/pour.rs#pour",
          "  - src/pour.rs#wash",
          "summary: \"tea: how\"",
          "---",
          "# Tea"
        ]
      )
    }
  )
  on_pages(w, %w[checked docs/TEA.md])
  text = (w.file)("/work/tea/docs/TEA.md")[:text]
  assert contains?(
    text,
    join_lines(
      [
        "---",
        "kind: reference",
        "summary: \"tea: how\"",
        "watches: src/pour.rs#pour, src/pour.rs#wash",
        "checked: 2027-03-01",
        "seal: "
      ]
    )
  )
  assert on_pages(w, ["check"])[:status] == 0
end

test "a page can set its own days"
  w = tea(
    {
      "docs/TEA.md" => unlines(
        [
          "---",
          "kind: explanation",
          "checked: 2027-02-20",
          "every: 5",
          "---",
          "# Tea"
        ]
      )
    }
  )
  assert on_pages(w, %w[debts --lines])[:line] ==
    "docs/TEA.md:1\tdue\twas checked 9 days ago and may go 5"
end

test "the next page is the one whose code moved, with what to do; nothing owed says so"
  w = tea(
    {
      "docs/A.md" => noted(
        join(map((n) -> "`src/#{to_s(n)}.rs`", range(0, 25)), " ")
      ),
      "docs/TEA.md" => replace(
        good_page,
        "checked: 2027-02-20",
        join_lines(["checked: 2027-02-20", "watches: src/pour.rs", "seal: old"])
      )
    }
  )
  assert contains?(on_pages(w, ["next"])[:line], "docs/TEA.md owes 1")
  on_pages(w, %w[checked docs/TEA.md])
  r = on_pages(w, ["next"])[:line]
  assert contains?(r, "docs/A.md owes 25")
  assert contains?(r, "  and 5 more")
  assert contains?(r, "→ name what is there now, or take the name out")
  assert on_pages(tea({}), ["next"])[:line] == "✅ no page of tea owes anything"
end

test "a long list of refusals is cut and counted, and the table names each page once"
  w = tea(
    {
      "docs/A.md" => noted(
        join(map((n) -> "`src/#{to_s(n)}.rs`", range(0, 70)), " ")
      )
    }
  )
  assert contains?(on_pages(w, ["check"])[:line], "… and 10 more")
  assert contains?(
    on_pages(w, ["debts"])[:line],
    "| docs/A.md | 70 | 0 | 70 | 0 | 0 | 0 | 0 |"
  )
  assert contains?(on_pages(w, ["debts"])[:line], "70 owed on 1; no ledger yet")
end

test "the pace can be set again, and a project without docs keeps its ledger at its root"
  w = shelf({"A.md" => noted("`src/a.rs`, `src/b.rs`"), "src/c.rs" => "x"})
  first_ = on_pages(w, ["record", "--receipt", "first-measure: as found"])
  assert first_[:line] == "written: pages.baseline: 2 owed, 1 less each week"
  assert on_pages(w, %w[record --pays 2])[:line] ==
    "written: pages.baseline: 2 owed, 2 less each week"
  assert contains?(
    (w.file)("/work/tea/pages.baseline")[:text],
    "# pays: 2 a week, from 2 on 2027-03-01"
  )
  assert contains?(
    on_pages(w, %w[check --today none])[:line],
    "pays 2 a week, no day to judge by"
  )
end

test "a page that git does not know gets no day, and a place two neighbours hold is not guessed"
  w = tea(
    {
      "docs/TEA.md" => unlines(
        ["---", "kind: explanation", "---", "`src/far.rs`"]
      )
    }
  )
  blind = merge(
    w,
    {
      run: fake([["git", [errs(128, "fatal: no such path")]]]).run,
      names: (_d) -> %w[/work/tea-set /work/tea-tin],
      there: (p) -> ends_with?(p, "src/far.rs")
    }
  )
  assert on_pages(blind, ["start"])[:line] ==
    "✅ 0 of 1 pages got the day git knows, 0 the seal of their day"
  two = merge(
    blind,
    {run: fake([["get-url origin", [says("git@github.com:me/tea.git")]]]).run}
  )
  assert contains?(
    on_pages(two, %w[mend --beside /work/tea-])[:line],
    "✅ 0 names"
  )
  assert contains?(
    on_pages(blind, %w[mend --beside /work/tea-])[:line],
    "✅ 0 names"
  )
  one = merge(blind, {names: (_d) -> ["/work/tea-set"]})
  assert contains?(
    on_pages(one, %w[mend --beside /work/tea-])[:line],
    "✅ 0 names"
  )
end

test "a project that cannot be read is named in the table and hides no other"
  w = tea({})
  r = door(
    merge(
      w,
      {
        names: (_d) -> %w[bad tea],
        there: (p) -> contains?(p, "bad/.git"),
        run: fake([["git", [errs(128, "fatal: broken")]]]).run
      }
    ),
    %w[fleet --all --dir .]
  )
  assert r[:status] == 2
  assert contains?(r[:line], "| tea | 2 | 0 |")
  assert contains?(r[:line], "❔ bad: ")
end

test "wrong words are answered with the right ones"
  w = tea({})
  assert door(w, ["walk"])[:status] == 64
  assert door(w, ["checked"])[:status] == 64
  assert door(w, %w[check --nope])[:status] != 0
  assert door(w, %w[check --help])[:status] == 0
  assert contains?(
    on_pages(w, %w[check --today soon])[:err],
    "`--today soon` is no day"
  )
end

test "a page that begins to watch is sealed as its own day was, so what moved since then is asked at once", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  dir = temp_dir("pages-start")
  root = path_join(dir, "tea")
  put_ = fn(path, text)
    full = path_join(root, path)
    mkdir_p(path_dirname(full))
    write_file(full, text)
  end
  git = fn(day, words)
    at = "#{day}T12:00:00"
    r = (host.run)(
      20000,
      append(
        [
          "env",
          "GIT_AUTHOR_DATE=#{at}",
          "GIT_COMMITTER_DATE=#{at}",
          "git",
          "-C",
          root,
          "-c",
          "user.name=t",
          "-c",
          "user.email=t@example.com",
          "-c",
          "core.hooksPath=/dev/null",
          "-c",
          "commit.gpgsign=false"
        ],
        words
      )
    )
    assert r.status == 0
  end
  page = fn(name)
    unlines(
      [
        "---",
        "kind: reference",
        "watches: src/pour.rs##{name}",
        "---",
        "# Tea #{name}",
        "how"
      ]
    )
  end
  put_("docs/POUR.md", page("pour"))
  put_("docs/WASH.md", page("wash"))
  put_("src/pour.rs", unlines(["fn pour() { hot() }", "fn wash() { cold() }"]))
  git("2027-02-01", %w[init -q])
  git("2027-02-01", %w[add .])
  git("2027-02-01", %w[commit -qm one])
  put_("src/pour.rs", unlines(["fn pour() { warm() }", "fn wash() { cold() }"]))
  git("2027-02-10", %w[commit -qam two])
  w = merge(host, {today: "2027-03-01", here: dir})
  assert contains?(
    on_pages(w, ["check"])[:line],
    "has no seal of what it watches"
  )
  assert on_pages(w, ["start"]) ==
    {
      status: 0,
      line: join_lines(
        [
          "🔴 docs/POUR.md what it watches changed since its day",
          "✅ 2 of 2 pages got the day git knows, 2 the seal of their day"
        ]
      )
    }
  r = on_pages(w, ["check"])
  assert r[:status] == 1
  assert contains?(
    r[:line],
    "❌ docs/POUR.md what it watches changed after 2027-02-01: src/pour.rs#pour"
  )
  assert not contains?(r[:line], "docs/WASH.md")
end
