@moduledoc """
genjou (現状) — the present state: one question put to its source, answered with the source and the time, once (`state`) or until it is settled (`wait`).

A target is one word, `KIND:PLACE`; `kinds` lists them. A reading of it is
`done`, `failed`, `pending` or `unknown`, always with why, the source asked
and when it answered. An answer that cannot be read is `unknown`, never
`pending`. `state` and `wait` share the same readings, so a wait can only
end on what `state` would say. Everything that touches the host goes
through a world, a record of functions, so a test hands in its own.

    parse("pid:12")[:kind] #=> "pid"
"""

use("deeta", [:json_at])
use("hikisuu", [:outcome])
use("hizuke", [:rfc3339_of_ms])
use("kyohi", [:exit_status])

use(
  "moji",
  %i[
    after_first
    after_last
    before_first
    before_last
    includes
    is_digit
    is_hex
    lines
    lower
    squish
    take_chars
    words
  ]
)

use("retsu", %i[find_first first flat_map is_empty last reject second size])
use("ronri", [:every])
use("shisutemu", %i[duration_text file_age_ms last_nonempty_line])

@doc """
there_or: a path when something is there, else the name to look up instead.

    there_or("/no/such/ps", "ps") #=> "ps"
"""
def there_or(path, name)
  if path_exists(path)
    path
  else
    name
  end
end

@doc """
host: the world of this machine: its own ps, since one that leaves out the state hides a dead process, and how to run a command for at most ms, read a file, tell the time, pause.
"""
def host()
  {
    ps: there_or("/bin/ps", "ps"),
    run: (ms, argv) -> exec_within(ms, *argv),
    file: read_host_file,
    now: () -> now_ms,
    pause: (ms) -> sleep_ms(ms),
    tell: (line) -> write_stderr(unlines([line]))
  }
end

@doc """
read_host_file: a file as {text, age_ms}, {missing: true} when nothing is there, or {why} when it is there and cannot be read.

    read_host_file("/no/such/file")[:missing] #=> true
"""
def read_host_file(path)
  if not path_exists(path)
    {missing: true}
  else
    begin
      {text: read_file(path), age_ms: file_age_ms(path)}
    rescue e
      {why: squish(e.message)}
    end
  end
end

@doc """
done: a reading that holds.

    done("x", "ps")[:verdict] #=> :done
"""
def done(why, source)
  {verdict: :done, why:, source:}
end

@doc """
failed: a reading that says it will not hold any more.

    failed("x", "ps")[:verdict] #=> :failed
"""
def failed(why, source)
  {verdict: :failed, why:, source:}
end

@doc """
pending: a reading that was understood and does not hold yet.

    pending("x", "ps")[:verdict] #=> :pending
"""
def pending(why, source)
  {verdict: :pending, why:, source:}
end

@doc """
unread: an answer that did not come or could not be understood; asking again may help.

    unread("x", "ps")[:final] #=> false
"""
def unread(why, source)
  unknown(why, source, false)
end

@doc """
unknowable: an answer that cannot be had by asking again: no permission, no such thing, nothing to judge by.

    unknowable("x", "ps")[:final] #=> true
"""
def unknowable(why, source)
  unknown(why, source, true)
end

@doc """
unknown: an answer that is not known, and whether that is the last word on it.

    unknown("x", "ps", true)[:verdict] #=> :unknown
"""
def unknown(why, source, final)
  {verdict: :unknown, why:, source:, final:}
end

@doc """
reading?: whether a value is a reading, rather than the answer it would be made from.

    reading?(done("x", "ps")) #=> true
"""
def reading?(v)
  map?(v) and not v[:verdict].nil?
end

@doc """
lasting?: whether a tool's error says that asking again changes nothing.

    lasting?("gh: Not Found (HTTP 404)") #=> true
    lasting?("gh: API rate limit exceeded (HTTP 403)") #=> false
"""
def lasting?(text)
  marks = [
    "HTTP 401",
    "HTTP 403",
    "HTTP 404",
    "HTTP 422",
    "(Forbidden)",
    "(Unauthorized)",
    "(NotFound)",
    "the server doesn't have a resource type",
    "does not exist"
  ]
  not includes(text, "rate limit") and any?((m) -> includes(text, m), marks)
end

@doc """
ask: the text a command prints, or a reading that says why there is none; a silent success is no answer.
"""
def ask(world, argv, source)
  cap = (world.run)(60000, argv) rescue nil
  if cap.nil?
    unknowable("#{first(argv)} could not be started", source)
  elsif cap.timed_out
    unread("no answer within 60s", source)
  elsif cap.status != 0
    why = squish(last_nonempty_line(cap.stderr))
    said = if why == ""
      "exit #{to_s(cap.status)} and no word why"
    else
      why
    end
    if lasting?(said)
      unknowable(said, source)
    else
      unread(said, source)
    end
  elsif squish(cap.stdout) == ""
    unread("exit 0 and an empty answer", source)
  else
    cap.stdout
  end
end

@doc """
ask_json: the document a command prints, a map or a list, or a reading that says why there is none.
"""
def ask_json(world, argv, source)
  text = ask(world, argv, source)
  if reading?(text)
    text
  else
    doc = json_read(text) rescue nil
    if map?(doc) or list?(doc)
      doc
    else
      unread("the answer is not a JSON document", source)
    end
  end
end

def gh(world, path)
  ask_json(world, ["gh", "api", path], "gh api #{path}")
end

def gh_pages(world, path)
  ask_json(
    world,
    ["gh", "api", "--paginate", "--slurp", path],
    "gh api #{path}"
  )
end

def short(sha)
  take_chars(to_s(sha), 8)
end

@doc """
some_of: the first names of a list, and how many more there are.

    some_of(["a", "b"]) #=> "a, b"
"""
def some_of(names)
  shown = join(take(6, names), ", ")
  if size(names) > 6
    "#{shown} and #{to_s(size(names) - 6)} more"
  else
    shown
  end
end

@doc """
count_word: a number with its noun, in the plural unless it is one.

    count_word(1, "check") #=> "1 check"
    count_word(0, "check") #=> "0 checks"
"""
def count_word(n, noun)
  if n == 1
    "1 #{noun}"
  else
    "#{to_s(n)} #{noun}s"
  end
end

@doc """
whole_number?: whether a word is a whole number above zero.

    whole_number?("12") #=> true
    whole_number?("0") #=> false
"""
def whole_number?(word)
  word != "" and every?(is_digit, split(word, "")) and to_int(word) > 0
end

def sha_like?(word, least)
  string?(word) and
    length(word) >= least and
    length(word) <= 40 and
    every?(is_hex, split(word, ""))
end

def filled?(parts)
  every?((p) -> p != nil and p != "", parts)
end

@doc """
repo_of: owner/repository from a word, or nil.

    repo_of("a/b") #=> "a/b"
    repo_of("a") #=> nil
"""
def repo_of(word)
  parts = split(word, "/")
  if size(parts) == 2 and filled?(parts)
    word
  end
end

@doc """
place_of: context, namespace and the last n names from CONTEXT/NAMESPACE/..., read from the right because a context may hold slashes.

    place_of("arn:x/c/ns/app", 1) #=> {context: "arn:x/c", namespace: "ns", names: ["app"]}
"""
def place_of(word, n)
  parts = split(word, "/")
  at = size(parts) - n - 1
  if at >= 1 and filled?(parts)
    {
      context: join(take(at, parts), "/"),
      namespace: parts[at],
      names: drop(at + 1, parts)
    }
  end
end

def parse_pid(rest)
  if whole_number?(rest)
    {pid: to_int(rest)}
  end
end

def parse_file(rest)
  if includes(rest, "::")
    path = before_first(rest, "::")
    text = after_first(rest, "::")
    if filled?([path, text])
      {path:, text:}
    end
  end
end

def parse_checks(rest)
  repo = repo_of(before_first(rest, "@"))
  sha = after_first(rest, "@")
  if repo != nil and sha_like?(sha, 40)
    {repo:, sha:}
  end
end

def parse_pr(rest)
  repo = repo_of(before_first(rest, "#"))
  tail = after_first(rest, "#")
  number = before_first(tail, "@")
  head = if includes(tail, "@")
    after_first(tail, "@")
  end
  if repo != nil and whole_number?(number) and (head.nil? or sha_like?(head, 7))
    {repo:, number: to_int(number), head:}
  end
end

def parse_on(rest)
  where = before_first(rest, "@")
  sha = after_first(rest, "@")
  parts = split(where, "/")
  if size(parts) >= 3 and filled?(parts) and sha_like?(sha, 40)
    {repo: join(take(2, parts), "/"), branch: join(drop(2, parts), "/"), sha:}
  end
end

def parse_argocd(rest)
  place = place_of(before_first(rest, "@"), 1)
  revision = if includes(rest, "@")
    after_first(rest, "@")
  end
  if place != nil and revision != ""
    assoc(place, :revision, revision)
  end
end

def parse_image(rest)
  place = place_of(before_first(rest, "@"), 1)
  image = after_first(rest, "@")
  if place != nil and
      includes(rest, "@") and
      includes(after_last(image, "/"), ":")
    assoc(place, :image, image)
  end
end

def parse_condition(rest)
  place = place_of(before_last(rest, "="), 2)
  type = after_last(rest, "=")
  if place != nil and includes(rest, "=") and type != ""
    assoc(place, :type, type)
  end
end

def parse_gone(rest)
  place_of(rest, 2)
end

@doc """
parse_sql: a query that only reads, one statement that begins with `select` or `with`, or nil.

    parse_sql("select 1 > 0") #=> {query: "select 1 > 0"}
    parse_sql("drop table a") #=> nil
"""
def parse_sql(rest)
  query = squish(rest)
  opens = lower(before_first(query, " "))
  if member?(opens, %w[select with]) and
      includes(query, " ") and
      not includes(query, ";")
    {query:}
  end
end

@doc """
kinds: the kinds of target: the word, its shape, what holds when it is done, how its place is read and how its source is asked.

    size(kinds) #=> 11
"""
def kinds()
  [
    {
      kind: "pid",
      shape: "pid:NUMBER",
      about: "the process has ended",
      parse: parse_pid,
      read: read_pid
    },
    {
      kind: "file",
      shape: "file:PATH::TEXT",
      about: "the file holds the text",
      parse: parse_file,
      read: read_text
    },
    {
      kind: "checks",
      shape: "checks:OWNER/REPO@FULL_SHA",
      about: "every check of the commit is complete and green",
      parse: parse_checks,
      read: read_checks
    },
    {
      kind: "merged",
      shape: "merged:OWNER/REPO#NUMBER[@HEAD]",
      about: "the pull request is merged, with that head",
      parse: parse_pr,
      read: read_merged
    },
    {
      kind: "pr",
      shape: "pr:OWNER/REPO#NUMBER[@HEAD]",
      about: "merged, and the checks of its head green, none missing or running",
      parse: parse_pr,
      read: read_pr
    },
    {
      kind: "on",
      shape: "on:OWNER/REPO/BRANCH@FULL_SHA",
      about: "the commit is on the branch at the remote",
      parse: parse_on,
      read: read_on
    },
    {
      kind: "argocd",
      shape: "argocd:CONTEXT/NAMESPACE/APP[@REVISION]",
      about: "the application has applied the revision, is healthy, and only objects to be removed are out of step",
      parse: parse_argocd,
      read: read_argocd
    },
    {
      kind: "image",
      shape: "image:CONTEXT/NAMESPACE/APP@IMAGE:TAG",
      about: "the application runs the image",
      parse: parse_image,
      read: read_image
    },
    {
      kind: "condition",
      shape: "condition:CONTEXT/NAMESPACE/KIND/NAME=TYPE",
      about: "the condition of the object is True",
      parse: parse_condition,
      read: read_condition
    },
    {
      kind: "gone",
      shape: "gone:CONTEXT/NAMESPACE/KIND/NAME",
      about: "the cluster says the object is not there",
      parse: parse_gone,
      read: read_gone
    },
    {
      kind: "sql",
      shape: "sql:SELECT ...",
      about: "the first value a DuckDB query answers is true; null is not known, and a second value says more",
      parse: parse_sql,
      read: read_sql
    }
  ]
end

def kind_named(name)
  find_first((k) -> k[:kind] == name, kinds)
end

def shapes()
  join(
    map((k) -> join_lines(["  #{k[:shape]}", "      #{k[:about]}"]), kinds),
    line_break
  )
end

@doc """
parse: a target word as a record, or {problem} that names what would be accepted.

    parse("pid:x")[:problem] #=> "pid:x does not read as pid:NUMBER"
"""
def parse(word)
  name = before_first(word, ":")
  k = if includes(word, ":")
    kind_named(name)
  end
  if k.nil?
    {
      problem: "#{word} names no kind of target; the kinds are #{join(map((r) -> r[:kind], kinds), ", ")}"
    }
  else
    place = (k.parse)(after_first(word, ":"))
    if place.nil?
      {problem: "#{word} does not read as #{k[:shape]}"}
    else
      assoc(assoc(place, :kind, name), :word, word)
    end
  end
end

@doc """
read: one reading of a target, stamped with the time; a source whose answer breaks the reader is an unread one. `seen` is what the last reading of the same target kept.
"""
def read(world, target, seen)
  k = kind_named(target[:kind])
  r = begin
    (k.read)(world, target, seen)
  rescue e
    unread(
      "the answer could not be understood: #{squish(e.message)}",
      target[:kind]
    )
  end
  assoc(r, :at_ms, (world.now)())
end

@doc """
read_pid: whether a process has ended. It is asked for together with process 1, so an answer without process 1 is no answer. A number that was never seen running is unknown, and a number with another start time was given to another process.
"""
def read_pid(world, target, seen)
  pid = to_s(target[:pid])
  source = "ps -p #{pid}"
  text = ask(
    world,
    [world.ps, "-o", "pid=,lstart=,stat=", "-p", "1,#{pid}"],
    source
  )
  if reading?(text)
    text
  else
    rows = map(words, lines(text))
    row = find_first((w) -> first(w) == pid, rows)
    started = if row != nil
      join(take(5, drop(1, row)), " ")
    end
    if find_first((w) -> first(w) == "1", rows).nil?
      unread("the answer does not even name process 1", source)
    elsif row != nil and any?((w) -> starts_with?(w, "Z"), drop(6, row))
      done("process #{pid} has ended; its exit code is not known", source)
    elsif seen.nil? and row.nil?
      unknowable(
        "no process #{pid} at the first look; whether it ended or never was is not known",
        source
      )
    elsif row.nil?
      done("process #{pid} has ended; its exit code is not known", source)
    elsif seen != nil and seen != started
      done(
        "process #{pid} has ended; the number now belongs to another process",
        source
      )
    else
      assoc(
        pending("process #{pid} runs since #{started}", source),
        :seen,
        started
      )
    end
  end
end

def read_text(world, target, _seen)
  path = target[:path]
  f = (world.file)(path)
  source = "file #{path}"
  if f[:missing]
    pending("there is no such file yet", source)
  elsif f[:text].nil?
    unread("the file cannot be read: #{to_s(f[:why])}", source)
  else
    line = find_first((l) -> includes(l, target[:text]), lines(f[:text]))
    age = duration_text(f[:age_ms] or 0)
    if line.nil?
      beside(
        pending("no line has the text", source),
        "#{count_word(size(lines(f[:text])), "line")}, last written #{age} ago"
      )
    else
      beside(
        done("it says \"#{take_chars(squish(line), 160)}\"", source),
        "last written #{age} ago"
      )
    end
  end
end

def run_state(status, conclusion)
  if status != "completed"
    :running
  elsif conclusion == "success"
    :green
  elsif member?(conclusion, %w[neutral skipped])
    :passed_over
  else
    :red
  end
end

def status_state(state)
  if state == "success"
    :green
  elsif state == "pending"
    :running
  else
    :red
  end
end

@doc """
suite_entries: what the workflow runs of a commit add to its checks: a run of GitHub Actions that still goes on may start jobs nobody sees yet, and one that ended badly without a job leaves no check at all.

    suite_entries([]) #=> []
"""
def suite_entries(suites)
  mine = filter((s) -> json_at(s, "app.slug") == "github-actions", suites)
  flat_map(
    mine,
    fn(s)
      state = run_state(s["status"], s["conclusion"])
      if state == :running
        [{name: "a workflow run not finished", state:}]
      elsif state == :red and s["latest_check_runs_count"] == 0
        [
          {
            name: "a workflow run without jobs: #{to_s(s["conclusion"])}",
            state:
          }
        ]
      else
        []
      end
    end
  )
end

@doc """
gathered: the rows under a key of all pages, or nil when they are fewer than the source counts.

    gathered([{"total_count" => 2, "rows" => [1]}], "rows") #=> nil
"""
def gathered(pages, key)
  rows = flat_map(pages, (p) -> get(p, key) or [])
  if not is_empty(pages) and size(rows) == first(pages)["total_count"]
    rows
  end
end

def named(entries, state)
  map((e) -> e[:name], filter((e) -> e[:state] == state, entries))
end

@doc """
judge_checks: all checks of a commit as one reading. Nothing there, or nothing that succeeded, is not green; a needed check nobody has started is missing.

    judge_checks([], [], "gh")[:late] #=> :unknown
"""
def judge_checks(entries, needed, source)
  running = named(entries, :running)
  red = named(entries, :red)
  green = named(entries, :green)
  names = map((e) -> e[:name], entries)
  missing = reject((n) -> member?(n, names), needed)
  bad = if is_empty(red)
    ""
  else
    "; red: #{some_of(red)}"
  end
  if is_empty(entries)
    assoc(pending("the commit has no checks", source), :late, :unknown)
  elsif not is_empty(running)
    pending(
      "#{to_s(size(running))} of #{count_word(size(entries), "check")} not finished: #{some_of(running)}#{bad}",
      source
    )
  elsif not is_empty(red)
    failed(
      "#{to_s(size(red))} of #{count_word(size(entries), "check")} red: #{some_of(red)}",
      source
    )
  elsif not is_empty(missing)
    pending("a needed check is missing: #{some_of(missing)}", source)
  elsif is_empty(green)
    unknowable(
      "all #{count_word(size(entries), "check")} were passed over, none succeeded",
      source
    )
  else
    over = size(entries) - size(green)
    done(
      "#{count_word(size(green), "check")} green, #{to_s(over)} passed over, 0 running",
      source
    )
  end
end

@doc """
checks_of: the reading of every check run, commit status and workflow run of a commit.
"""
def checks_of(world, repo, sha, needed)
  base = "repos/#{repo}/commits/#{sha}"
  runs = gh_pages(world, "#{base}/check-runs?per_page=100")
  if reading?(runs)
    runs
  else
    statuses = gh_pages(world, "#{base}/status?per_page=100")
    if reading?(statuses)
      statuses
    else
      suites = gh_pages(world, "#{base}/check-suites?per_page=100")
      if reading?(suites)
        suites
      else
        checks_from(runs, statuses, suites, needed, "gh api #{base}")
      end
    end
  end
end

def checks_from(runs, statuses, suites, needed, source)
  a = gathered(runs, "check_runs")
  b = gathered(statuses, "statuses")
  c = gathered(suites, "check_suites")
  if a.nil? or b.nil? or c.nil?
    unread("fewer checks came than GitHub counts", source)
  else
    entries = append(
      map(
        fn(r)
          {name: r["name"], state: run_state(r["status"], r["conclusion"])}
        end,
        a
      ),
      map((s) -> {name: s["context"], state: status_state(s["state"])}, b),
      suite_entries(c)
    )
    judge_checks(entries, needed, source)
  end
end

def read_checks(world, target, _seen)
  checks_of(world, target[:repo], target[:sha], [])
end

@doc """
needed_checks: the checks a branch requires, by its protection and by its rules, or the reading that says why they cannot be known. A plan without rules has none.
"""
def needed_checks(world, repo, branch)
  b = gh(world, "repos/#{repo}/branches/#{branch}")
  if reading?(b)
    b
  else
    rules = gh(world, "repos/#{repo}/rules/branches/#{branch}?per_page=100")
    by_rule = if reading?(rules) and includes(rules[:why], "Upgrade to GitHub")
      []
    elsif reading?(rules)
      rules
    else
      flat_map(
        rules,
        fn(r)
          map(
            (c) -> c["context"],
            json_at(r, "parameters.required_status_checks") or []
          )
        end
      )
    end
    if reading?(by_rule)
      by_rule
    else
      append(
        json_at(b, "protection.required_status_checks.contexts") or [],
        by_rule
      )
    end
  end
end

@doc """
judge_merged: a pull request as a reading: merged with the head that was named, closed without a merge, or still open.

    judge_merged({"merged" => false, "state" => "closed", "head" => {"sha" => "abc"}}, nil, "gh")[:verdict] #=> :failed
"""
def judge_merged(pr, head, source)
  sha = json_at(pr, "head.sha")
  if sha.nil? or not boolean?(pr["merged"])
    unread("the answer names no head or no merge state", source)
  elsif pr["merged"] and head != nil and not starts_with?(sha, head)
    failed(
      "merged at #{to_s(pr["merged_at"])}, but with head #{short(sha)}, not #{short(head)}",
      source
    )
  elsif pr["merged"]
    done(
      "merged at #{to_s(pr["merged_at"])} with head #{short(sha)} as #{short(pr["merge_commit_sha"])} into #{to_s(json_at(pr, "base.ref"))}",
      source
    )
  elsif pr["state"] == "closed"
    failed("closed without a merge; head #{short(sha)}", source)
  else
    pending("open, not merged; head #{short(sha)}", source)
  end
end

def read_merged(world, target, _seen)
  path = "repos/#{target[:repo]}/pulls/#{to_s(target[:number])}"
  pr = gh(world, path)
  if reading?(pr)
    pr
  else
    judge_merged(pr, target[:head], "gh api #{path}")
  end
end

@doc """
both: two readings as one: what fails or is open in either decides before what is unknown, since one no settles the pair.

    both(done("a", "x"), unread("b", "y"))[:verdict] #=> :unknown
    both(failed("a", "x"), unread("b", "y"))[:verdict] #=> :failed
"""
def both(a, b)
  decided = find_first(
    (v) -> a[:verdict] == v or b[:verdict] == v,
    %i[failed pending unknown done]
  )
  lead = if a[:verdict] == decided
    a
  else
    b
  end
  assoc(
    assoc(lead, :why, "#{a[:why]}; checks: #{b[:why]}"),
    :source,
    "#{a[:source]}, #{b[:source]}"
  )
end

def read_pr(world, target, _seen)
  path = "repos/#{target[:repo]}/pulls/#{to_s(target[:number])}"
  pr = gh(world, path)
  if reading?(pr)
    pr
  else
    merged = judge_merged(pr, target[:head], "gh api #{path}")
    sha = json_at(pr, "head.sha")
    if sha.nil?
      merged
    else
      needed = needed_checks(world, target[:repo], json_at(pr, "base.ref"))
      checks = if reading?(needed)
        needed
      else
        noted(checks_of(world, target[:repo], sha, needed), needed)
      end
      both(merged, checks)
    end
  end
end

@doc """
noted: a green reading that also says what the branch requires, because without a list nobody can tell that a check is missing.

    noted(done("2 checks green", "gh"), [])[:why] #=> "2 checks green; the branch requires none by name"
"""
def noted(checks, needed)
  if checks[:verdict] != :done
    checks
  elsif is_empty(needed)
    assoc(checks, :why, "#{checks[:why]}; the branch requires none by name")
  else
    assoc(
      checks,
      :why,
      "#{checks[:why]}; #{to_s(size(needed))} required, 0 missing"
    )
  end
end

@doc """
read_on: whether a commit is on a branch at the remote: git asks the remote for the branch's head, then GitHub compares the two.
"""
def read_on(world, target, _seen)
  ref = "refs/heads/#{target[:branch]}"
  url = "git@github.com:#{target[:repo]}.git"
  source = "git ls-remote #{url} #{ref}"
  text = ask(
    world,
    [
      "git",
      "-c",
      "core.sshCommand=ssh -o BatchMode=yes",
      "ls-remote",
      url,
      ref,
      "HEAD"
    ],
    source
  )
  if reading?(text)
    text
  else
    row = find_first((w) -> second(w) == ref, map(words, lines(text)))
    head = if row != nil
      first(row)
    end
    if row.nil? and includes(text, "HEAD")
      unknowable("the remote has no branch #{target[:branch]}", source)
    elsif not sha_like?(head, 40)
      unread("the answer names no commit", source)
    elsif head == target[:sha]
      done("#{short(head)} is the head of #{target[:branch]}", source)
    else
      compared(world, target, head, source)
    end
  end
end

@doc """
uncompared: why a comparison has no answer: a commit GitHub never got was never pushed, which is a plain no; any other refusal is not known.
"""
def uncompared(world, target, head, refusal, source)
  path = "repos/#{target[:repo]}/commits/#{target[:sha]}"
  commit = gh(world, path)
  asked = "#{source}, gh api #{path}"
  if reading?(commit) and includes(commit[:why], "No commit found")
    pending(
      "#{short(target[:sha])} is not at the remote at all; #{target[:branch]} is at #{short(head)}",
      asked
    )
  else
    assoc(
      assoc(
        refusal,
        :why,
        "#{target[:branch]} is at #{short(head)}; the two could not be compared: #{refusal[:why]}"
      ),
      :source,
      asked
    )
  end
end

def compared(world, target, head, source)
  path = "repos/#{target[:repo]}/compare/#{target[:sha]}...#{head}?per_page=1"
  asked = "#{source}, gh api #{path}"
  doc = gh(world, path)
  branch = target[:branch]
  if reading?(doc)
    uncompared(world, target, head, doc, source)
  elsif member?(doc["status"], %w[ahead identical])
    done(
      "#{short(target[:sha])} is on #{branch}, #{count_word(doc["ahead_by"], "commit")} behind its head #{short(head)}",
      asked
    )
  elsif member?(doc["status"], %w[behind diverged])
    pending(
      "#{short(target[:sha])} is not on #{branch}, whose head is #{short(head)}",
      asked
    )
  else
    unread("the comparison names no status", asked)
  end
end

def kube(world, target, kind, name)
  ask_json(
    world,
    [
      "kubectl",
      "--context",
      target[:context],
      "-n",
      target[:namespace],
      "get",
      kind,
      name,
      "--request-timeout=30s",
      "-o",
      "json"
    ],
    kube_source(target, kind, name)
  )
end

def kube_source(target, kind, name)
  "kubectl #{target[:context]}/#{target[:namespace]} get #{kind} #{name}"
end

def application(world, target)
  kube(world, target, "applications.argoproj.io", first(target[:names]))
end

@doc """
same_revision?: whether a revision is the one named; seven or more hex characters may stand for a longer one.

    same_revision?("0123456789", "0123456") #=> true
    same_revision?("1.2.30", "1.2.3") #=> false
"""
def same_revision?(revision, wanted)
  revision == wanted or
    string?(revision) and
      sha_like?(wanted, 7) and
      starts_with?(revision, wanted)
end

def revisions_at(doc, path)
  one = json_at(doc, "#{path}.revision")
  many = json_at(doc, "#{path}.revisions") or []
  reject(
    (r) -> r.nil? or r == "",
    if one.nil?
      many
    else
      append([one], many)
    end
  )
end

def object_name(r)
  "#{to_s(r["kind"])}/#{to_s(r["name"])}"
end

@doc """
judge_argocd: an application as a reading. Its word "Synced" is not asked for: an application that only waits for objects to be removed never says it. What counts is the revision it was compared with, its last operation, every object out of step, and its health.

    judge_argocd({}, nil, "kubectl")[:verdict] #=> :unknown
"""
def judge_argocd(app, wanted, source)
  stands = revisions_at(app, "status.sync")
  applied = revisions_at(app, "status.operationState.syncResult")
  phase = json_at(app, "status.operationState.phase")
  health = json_at(app, "status.health.status")
  sync = json_at(app, "status.sync.status")
  resources = json_at(app, "status.resources") or []
  out = filter((r) -> r["status"] != "Synced" and r["hook"] != true, resources)
  leaving = map(object_name, filter((r) -> r["requiresPruning"] == true, out))
  behind = map(object_name, reject((r) -> r["requiresPruning"] == true, out))
  past = filter(
    (h) -> wanted != nil and same_revision?(h["revision"], wanted),
    json_at(app, "status.history") or []
  )
  error = find_first(
    (c) -> c["type"] == "ComparisonError",
    json_at(app, "status.conditions") or []
  )
  here = wanted.nil? or any?((r) -> same_revision?(r, wanted), stands)
  now = join(map(short, stands), ", ")
  tail = "last operation #{to_s(phase)} at #{to_s(json_at(app, "status.operationState.finishedAt"))} applied #{join(map(short, applied), ", ")}; compared at #{to_s(json_at(app, "status.reconciledAt"))}"
  if error != nil
    unread(
      "Argo CD cannot compare: #{take_chars(squish(to_s(error["message"])), 200)}",
      source
    )
  elsif is_empty(stands) or health.nil? or sync.nil? or sync == "Unknown"
    unread("the application names no revision, health or comparison", source)
  elsif not here and not is_empty(past)
    unknowable(
      "it applied #{short(wanted)} at #{to_s(last(past)["deployedAt"])}, but stands at #{now} now, so the state of #{short(wanted)} cannot be read any more",
      source
    )
  elsif not here
    beside(pending("it stands at #{now}, not #{short(wanted)}", source), tail)
  elsif member?(phase, %w[Running Terminating])
    pending("the operation at #{now} still runs", source)
  elsif member?(phase, %w[Failed Error]) and
      not is_empty(behind) and
      any?((r) -> member?(r, stands), applied)
    failed(
      "the operation at #{now} failed: #{take_chars(squish(to_s(json_at(app, "status.operationState.message"))), 200)}",
      source
    )
  elsif not is_empty(behind)
    beside(pending("at #{now}, out of step: #{some_of(behind)}", source), tail)
  elsif sync != "Synced" and is_empty(leaving)
    pending("at #{now}, #{sync} but it names no object", source)
  elsif health != "Healthy"
    pending("at #{now}, but its health is #{health}", source)
  else
    over = if is_empty(leaving)
      "nothing out of step"
    else
      "only to be removed: #{some_of(leaving)}"
    end
    beside(done("it has applied #{now}, healthy, #{over}", source), tail)
  end
end

def read_argocd(world, target, _seen)
  judged_application(world, target, :revision, judge_argocd)
end

@doc """
judged_application: what `judge` says of a target's application and the field of the target it is asked about, or the reading that stands in for an application nobody could read.
"""
def judged_application(world, target, asked, judge)
  app = application(world, target)
  if reading?(app)
    app
  else
    judge(
      app,
      get(target, asked),
      kube_source(target, "application", first(target[:names]))
    )
  end
end

@doc """
judge_image: whether the images an application runs hold the one named, with or without its digest, and which others of the same repository run beside it.

    judge_image({}, "a:1", "kubectl")[:verdict] #=> :unknown
"""
def judge_image(app, image, source)
  images = json_at(app, "status.summary.images") or []
  held = filter((i) -> i == image or starts_with?(i, "#{image}@"), images)
  repository = before_first(before_last(before_first(image, "@"), ":"), "@")
  beside = filter(
    (i) -> starts_with?(i, "#{repository}:") and not member?(i, held),
    images
  )
  others = if is_empty(beside)
    ""
  else
    "; of the same repository also: #{some_of(beside)}"
  end
  if is_empty(images)
    unread("the application names no image", source)
  elsif is_empty(held)
    pending(
      "#{image} is not among its #{count_word(size(images), "image")}#{others}",
      source
    )
  else
    done("it runs #{first(held)}#{others}", source)
  end
end

def read_image(world, target, _seen)
  judged_application(world, target, :image, judge_image)
end

def absent?(r)
  reading?(r) and includes(r[:why], "(NotFound)")
end

@doc """
judge_condition: one condition of an object: True for the newest generation, or what it says instead; a Job that failed never completes.

    judge_condition({}, "Ready", "kubectl")[:verdict] #=> :pending
"""
def judge_condition(doc, type, source)
  conditions = json_at(doc, "status.conditions") or []
  named = (t) -> find_first((c) -> c["type"] == t, conditions)
  c = named(type)
  generation = json_at(doc, "metadata.generation")
  observed = if c != nil and c["observedGeneration"] != nil
    c["observedGeneration"]
  else
    json_at(doc, "status.observedGeneration")
  end
  broken = named("Failed")
  if doc["kind"] == "Job" and
      type != "Failed" and
      broken != nil and
      broken["status"] == "True"
    failed("the Job failed: #{to_s(broken["reason"])}", source)
  elsif c.nil?
    pending(
      "it has no condition #{type}; it has: #{some_of(map((x) -> to_s(x["type"]), conditions))}",
      source
    )
  elsif integer?(generation) and integer?(observed) and observed < generation
    pending(
      "#{type} is #{to_s(c["status"])} for generation #{to_s(observed)}, the object is at #{to_s(generation)}",
      source
    )
  elsif c["status"] == "True"
    done("#{type} is True since #{to_s(c["lastTransitionTime"])}", source)
  else
    pending(
      "#{type} is #{to_s(c["status"])}: #{to_s(c["reason"])} #{take_chars(squish(to_s(c["message"])), 160)}",
      source
    )
  end
end

def read_condition(world, target, _seen)
  kind = first(target[:names])
  name = second(target[:names])
  source = kube_source(target, kind, name)
  doc = kube(world, target, kind, name)
  if absent?(doc)
    pending("the object is not there", source)
  elsif reading?(doc)
    doc
  else
    judge_condition(doc, target[:type], source)
  end
end

@doc """
judge_sql: the reading of the first line a query answered: true holds, false does not yet, anything else is not known.

    judge_sql("true", "duckdb")[:verdict] #=> :done
    judge_sql("false|3 of 9", "duckdb")[:why] #=> "the query answers false: 3 of 9"
"""
def judge_sql(line, source)
  said = squish(before_first(line, "|"))
  more = if includes(line, "|")
    ": #{squish(after_first(line, "|"))}"
  else
    ""
  end
  if said == "true"
    done("the query answers true#{more}", source)
  elsif said == "false"
    pending("the query answers false#{more}", source)
  else
    unknowable("the query answers neither true nor false#{more}", source)
  end
end

def read_sql(world, target, _seen)
  out = ask(
    world,
    [
      "duckdb",
      "-init",
      "/dev/null",
      "-noheader",
      "-list",
      "-nullvalue",
      "null",
      "-c",
      target[:query]
    ],
    "duckdb"
  )
  if reading?(out)
    out
  else
    judge_sql(first(lines(out)), "duckdb")
  end
end

@doc """
read_gone: whether an object is gone: only the cluster's own NotFound says so. An empty answer, a refused one or an unknown kind says nothing.
"""
def read_gone(world, target, _seen)
  kind = first(target[:names])
  name = second(target[:names])
  source = kube_source(target, kind, name)
  doc = kube(world, target, kind, name)
  if absent?(doc)
    done("the cluster has no #{kind} #{name} in #{target[:namespace]}", source)
  elsif reading?(doc)
    doc
  elsif json_at(doc, "metadata.name") != name
    unread("the answer names another object", source)
  elsif json_at(doc, "metadata.deletionTimestamp") != nil
    pending(
      "it still stands, asked to go at #{to_s(json_at(doc, "metadata.deletionTimestamp"))}; held by #{some_of(json_at(doc, "metadata.finalizers") or [])}",
      source
    )
  else
    pending("it still stands and nobody asked it to go", source)
  end
end

def clock(ms)
  "#{take_chars(rfc3339_of_ms(ms), 19)}Z"
end

@doc """
beside: a reading with a detail that moves at every look, such as an age: it is told, but a change of it is no news.

    beside(done("x", "ps"), "5s old")[:beside] #=> "5s old"
"""
def beside(r, detail)
  assoc(r, :beside, detail)
end

@doc """
told: one target's reading as text: why, what moves beside it, the source and the time.
"""
def told(target, r)
  detail = if r[:beside].nil?
    ""
  else
    "; #{r[:beside]}"
  end
  "#{target[:word]}: #{r[:why]}#{detail} (#{r[:source]}, #{clock(r[:at_ms])})"
end

@doc """
entries_of: the targets of a wait, each with no reading yet.

    entries_of([1]) #=> [{target: 1, reading: nil, settled: false, misses: 0, held: 0}]
"""
def entries_of(targets)
  map(
    (target) -> {target:, reading: nil, settled: false, misses: 0, held: 0},
    targets
  )
end

@doc """
advance: one target after one more reading. A done reading of checks must come twice, because a commit's checks appear one after another; an unread answer settles only after `unreadable` in a row.
"""
def advance(world, opts, e)
  if e[:settled]
    e
  else
    kept = if e[:reading] != nil
      e[:reading][:seen]
    end
    r = read(world, e[:target], kept)
    v = r[:verdict]
    misses = if v == :unknown
      e[:misses] + 1
    else
      0
    end
    held = if v == :done
      e[:held] + 1
    else
      0
    end
    wanted = if member?(e[:target][:kind], %w[checks pr])
      2
    else
      1
    end
    settled = v == :failed or
      v == :done and held >= wanted or
      v == :unknown and (r[:final] or misses >= opts[:unreadable])
    {
      target: e[:target],
      reading: if v == :unknown and kept != nil
        assoc(r, :seen, kept)
      else
        r
      end,
      settled:,
      misses:,
      held:
    }
  end
end

def with_verdict(entries, v)
  filter((e) -> e[:settled] and e[:reading][:verdict] == v, entries)
end

@doc """
ended: how a wait ends with these entries, as {verdict, entries that decide it}, or nil while it is open. All of them: one failed or unknown ends it. The first of them: one done ends it, and it fails only when none is left.

    ended(entries_of([1]), false) #=> nil
"""
def ended(entries, first_only)
  won = with_verdict(entries, :done)
  lost = with_verdict(entries, :failed)
  blind = with_verdict(entries, :unknown)
  over = every?((e) -> e[:settled], entries)
  if first_only and not is_empty(won)
    {verdict: :done, entries: won}
  elsif first_only and not over
    nil
  elsif not is_empty(lost) and (not first_only or is_empty(blind))
    {verdict: :failed, entries: lost}
  elsif not is_empty(blind)
    {verdict: :unknown, entries: blind}
  elsif over
    {verdict: :done, entries: won}
  end
end

@doc """
out_of_time: the end of a wait whose time is up: failed when the last answers were understood, unknown when one was not.
"""
def out_of_time(entries, timeout_s)
  open = reject((e) -> e[:settled], entries)
  dark = filter(
    (e) -> e[:reading][:verdict] == :unknown or e[:reading][:late] == :unknown,
    open
  )
  {
    verdict: if is_empty(dark)
      :failed
    else
      :unknown
    end,
    entries: if is_empty(dark)
      open
    else
      dark
    end,
    late: "not within #{duration_text(timeout_s * 1000)}; last answer: "
  }
end

VERDICT_WORDS = {unknown: "not known"}

@doc """
verdict_word: a verdict as a person reads it.

    verdict_word(:unknown) #=> "not known"
    verdict_word(:done) #=> "done"
"""
def verdict_word(v)
  get(VERDICT_WORDS, v) or to_s(v)
end

def status_of_verdict(v)
  if v == :done
    0
  elsif v == :failed
    1
  else
    2
  end
end

def end_line(o)
  "#{verdict_word(o[:verdict])}: #{o[:late] or ""}#{join(map((e) -> told(e[:target], e[:reading]), o[:entries]), "; ")}"
end

@doc """
sign: what a wait says about one target after a reading: at once when the answer cannot be read, when it changed, or when the beat is due; nil otherwise.
"""
def sign(before, after, due, opts)
  r = after[:reading]
  changed = before[:reading].nil? or before[:reading][:why] != r[:why]
  if before[:settled]
    nil
  elsif r[:verdict] == :unknown and not after[:settled]
    "cannot be read (#{to_s(after[:misses])} of #{to_s(opts[:unreadable])}): #{told(after[:target], r)}"
  elsif r[:verdict] == :done and not after[:settled]
    "done once, one more look: #{told(after[:target], r)}"
  elsif after[:settled]
    "#{verdict_word(r[:verdict])}: #{told(after[:target], r)}"
  elsif changed or due
    "waiting: #{told(after[:target], r)}"
  end
end

@doc """
wait: read the targets until the wait ends, telling signs of life through the world, and answer {verdict, status, line}. The deadline always gets a last reading.
"""
def wait(world, opts, targets)
  started = (world.now)()
  deadline = started + opts[:timeout_s] * 1000
  which = if opts[:first] and size(targets) > 1
    "the first of "
  else
    ""
  end
  (world.tell)(
    "waiting for #{which}#{join(map((t) -> t[:word], targets), ", ")}; a look every #{to_s(opts[:every_s])}s, until #{clock(deadline)} at the latest"
  )
  o = look(world, opts, entries_of(targets), deadline, started)
  {
    verdict: o[:verdict],
    status: status_of_verdict(o[:verdict]),
    line: end_line(o)
  }
end

def look(world, opts, entries, deadline, spoke)
  after = map((e) -> advance(world, opts, e), entries)
  now = (world.now)()
  due = now - spoke >= opts[:beat_s] * 1000
  signs = reject(
    (s) -> s.nil?,
    map((i) -> sign(entries[i], after[i], due, opts), range(0, size(after)))
  )
  left = duration_text(blue::max(0, deadline - now))
  map((s) -> (world.tell)("#{clock(now)} #{s}; #{left} left"), signs)
  o = ended(after, opts[:first])
  if o != nil
    o
  elsif now >= deadline
    out_of_time(after, opts[:timeout_s])
  else
    every = blue::min(opts[:every_s], opts[:beat_s]) * 1000
    (world.pause)(blue::min(every, deadline - now))
    look(
      world,
      opts,
      after,
      deadline,
      if is_empty(signs)
        spoke
      else
        now
      end
    )
  end
end

@doc """
answer_word: a reading as the answer to "is it so": yes, no, or not known.

    answer_word(done("x", "ps")) #=> "yes"
    answer_word(judge_checks([], [], "gh")) #=> "not known"
"""
def answer_word(r)
  if r[:verdict] == :done
    "yes"
  elsif r[:verdict] == :unknown or r[:late] == :unknown
    "not known"
  else
    "no"
  end
end

@doc """
state: read each target once and answer {status, line}: a line for each, exit 0 when all are yes, 1 when one is no, 2 when one is not known and none is no.
"""
def state(world, targets)
  rows = map((t) -> {target: t, reading: read(world, t, nil)}, targets)
  answers = map((r) -> answer_word(r[:reading]), rows)
  status = if member?("no", answers)
    1
  elsif member?("not known", answers)
    2
  else
    0
  end
  {
    status:,
    line: join(
      map(
        (r) -> "#{answer_word(r[:reading])}: #{told(r[:target], r[:reading])}",
        rows
      ),
      line_break
    )
  }
end

def targets_slot()
  [{name: :targets, many: true, about: "KIND:PLACE, one or more"}]
end

@doc """
verb_line: wait takes limits, so that no wait is without an end or silent for long; state takes targets only.

    get(verb_line("state"), :name) #=> "shinchoku state"
"""
def verb_line(verb)
  if verb == "wait"
    {
      name: "shinchoku wait",
      about: join_lines(
        [
          "wait until all targets are done; the last line is done, failed or not known (exit 0, 1, 2)",
          "",
          "targets:",
          shapes
        ]
      ),
      flags: {
        first: {
          default: false,
          about: "end with the first target that is done"
        },
        timeout_s: {default: 1800, min: 1, about: "the longest wait"},
        every_s: {default: 30, min: 1, about: "seconds between two looks"},
        beat_s: {
          default: 120,
          min: 1,
          about: "the longest silence, at most 300"
        },
        unreadable: {
          default: 3,
          min: 1,
          about: "unreadable answers in a row that end the wait as not known"
        }
      },
      positional: targets_slot
    }
  else
    {
      name: "shinchoku state",
      about: join_lines(
        [
          "say once whether each target holds, with source and time: yes, no or not known (exit 0, 1, 2)",
          "",
          "targets:",
          shapes
        ]
      ),
      positional: targets_slot
    }
  end
end

def refused(verb, why)
  {
    status: exit_status(:usage),
    err: join_lines(["shinchoku #{verb}: #{why}", "targets:", shapes])
  }
end

@doc """
door: a verb with its words, answered as {status, line} or, for a line that asks nothing readable, {status, err}.

    get(door(host, "wait", []), :status) #=> 64
"""
def door(world, verb, args)
  o = outcome(args, verb_line(verb))
  if o[:kind] == :usage
    {status: o[:status], err: o[:text]}
  elsif o[:kind] != :run
    {status: 0, line: o[:text]}
  else
    opts = o[:opts]
    targets = map(parse, opts[:targets])
    wrong = find_first((t) -> t[:problem] != nil, targets)
    if is_empty(targets)
      refused(verb, "name at least one target")
    elsif wrong != nil
      refused(verb, wrong[:problem])
    elsif verb == "wait" and opts[:beat_s] > 300
      refused(verb, "--beat-s is at most 300: a wait shows a sign of life")
    elsif verb == "wait" and
        any?((t) -> t[:kind] == "argocd" and t[:revision].nil?, targets)
      refused(verb, "a wait for an application names its @REVISION")
    elsif verb == "wait"
      wait(world, opts, targets)
    else
      state(world, targets)
    end
  end
end

def says(text)
  [[:status, 0], [:stdout, text], [:stderr, ""], [:timed_out, false]]
end

def errs(status, text)
  [[:status, status], [:stdout, ""], [:stderr, text], [:timed_out, false]]
end

def hangs()
  [[:status, -1], [:stdout, ""], [:stderr, ""], [:timed_out, true]]
end

def doc(v)
  says(json_stringify(v))
end

@doc """
fake: a world whose clock moves only when a wait pauses, and whose commands answer from rows of [words of the command line, answers]: each call takes the next answer and the last one repeats. Lines told and pauses are kept in cells.
"""
def fake(rows)
  time = cell(0)
  calls = map((_r) -> cell(0), rows)
  heard = cell([])
  {
    ps: "ps",
    run: fn(_ms, argv)
      line = join(argv, " ")
      i = find_first(
        (n) -> includes(line, first(rows[n])),
        range(0, size(rows))
      )
      if i.nil?
        raise(:not_found, "no answer for #{line}")
      end
      answers = second(rows[i])
      n = cell_get(calls[i])
      cell_put(calls[i], n + 1)
      answers[blue::min(n, size(answers) - 1)]
    end,
    file: fn(path)
      i = find_first((n) -> first(rows[n]) == path, range(0, size(rows)))
      answers = second(rows[i])
      n = cell_get(calls[i])
      cell_put(calls[i], n + 1)
      answers[blue::min(n, size(answers) - 1)]
    end,
    now: () -> cell_get(time),
    pause: (ms) -> cell_put(time, cell_get(time) + ms),
    tell: (line) -> cell_put(heard, append(cell_get(heard), [line])),
    heard:
  }
end

def heard(world, text)
  size(filter((l) -> includes(l, text), cell_get(world[:heard])))
end

SHA = "0123456789012345678901234567890123456789"

HEAD = "abcdefabcdefabcdefabcdefabcdefabcdefabcd"

def ps(rows)
  says(unlines(append(["    1 Mon Dec  1 00:00:00 2026 Ss"], rows)))
end

def alive(started)
  ps(["   77 Mon Dec #{started} 00:00:00 2026"])
end

def check_run(name, status, conclusion)
  {"name" => name, "status" => status, "conclusion" => conclusion}
end

def page(key, rows)
  doc(
    [
      reduce(
        (m, e) -> assoc(m, first(e), second(e)),
        {},
        [["total_count", size(rows)], [key, rows]]
      )
    ]
  )
end

def suite(status, conclusion, runs)
  {
    "app" => {"slug" => "github-actions"},
    "status" => status,
    "conclusion" => conclusion,
    "latest_check_runs_count" => runs
  }
end

def commit_rows(runs, statuses, suites)
  [
    ["/check-runs", [page("check_runs", runs)]],
    ["/status?", [page("statuses", statuses)]],
    ["/check-suites", [page("check_suites", suites)]]
  ]
end

def pull(merged, state)
  doc(
    {
      "merged" => merged,
      "state" => state,
      "merged_at" => "T",
      "merge_commit_sha" => HEAD,
      "head" => {"sha" => SHA},
      "base" => {"ref" => "main"}
    }
  )
end

def branch_needs(names)
  doc({"protection" => {"required_status_checks" => {"contexts" => names}}})
end

def app(stands, sync, health, resources)
  {
    "status" => {
      "sync" => {"revision" => stands, "status" => sync},
      "health" => {"status" => health},
      "resources" => resources,
      "history" => [{"revision" => SHA, "deployedAt" => "T"}],
      "operationState" => {
        "phase" => "Succeeded",
        "syncResult" => {"revision" => stands}
      },
      "summary" => {"images" => %w[r/i:1@sha256:aa r/i:2]}
    }
  }
end

def leaving_object()
  {
    "kind" => "ConfigMap",
    "name" => "old",
    "status" => "OutOfSync",
    "requiresPruning" => true
  }
end

def lagging_object()
  {"kind" => "Deployment", "name" => "web", "status" => "OutOfSync"}
end

def asked(rows, word)
  read(fake(rows), parse(word), nil)
end

def on_wait(world, args)
  door(world, "wait", args)
end

test "a path that is there is taken, and one that is not gives the name to look up"
  assert there_or("/", "ps") == "/"
  assert there_or("/no/such/ps", "ps") == "ps"
end

test "a target word reads as its record, and a wrong one is refused with the shape that fits"
  assert parse("pid:12")[:pid] == 12
  assert parse("on:a/b/feat/x@#{SHA}")[:branch] == "feat/x"
  assert parse("argocd:arn:aws/c/ns/app@#{SHA}")[:context] == "arn:aws/c"
  assert parse("argocd:c/ns/app")[:revision].nil?
  assert parse("image:c/ns/app@r/i:1@sha256:aa")[:image] == "r/i:1@sha256:aa"
  assert parse("condition:c/ns/job/x=Complete")[:type] == "Complete"
  assert parse("file:/a::b::c")[:text] == "b::c"
  wrong = [
    "",
    "pid",
    "pid:0",
    "pid:-1",
    "file:/a",
    "file:::x",
    "checks:a/b@0123456",
    "checks:a@#{SHA}",
    "merged:a/b",
    "merged:a/b#x",
    "merged:a/b#1@zz",
    "on:a/b@#{SHA}",
    "argocd:ns/app",
    "argocd:c/ns/app@",
    "image:c/ns/app@r/i",
    "condition:c/ns/job/x",
    "gone:ns/job/x",
    "podd:1"
  ]
  assert every?((w) -> parse(w)[:problem] != nil, wrong)
  assert includes(parse("podd:1")[:problem], "argocd")
  assert includes(parse("pid:x")[:problem], "pid:NUMBER")
end

test "the door refuses no target, a wrong word, a long silence and a wait without a revision, and asks nothing"
  w = fake([])
  assert door(w, "wait", [])[:status] == 64
  assert door(w, "state", ["podd:1"])[:status] == 64
  assert on_wait(w, %w[--beat-s 301 pid:7])[:status] == 64
  assert on_wait(w, %w[--timeout-s 0 pid:7])[:status] == 64
  assert on_wait(w, ["argocd:c/ns/app"])[:status] == 64
  assert is_empty(cell_get(w[:heard]))
  assert door(w, "wait", ["--help"])[:status] == 0
end

test "an empty answer with exit 0, a time out and a text that is no JSON are unknown, never pending"
  target = "gone:c/ns/configmap/x"
  assert asked([["kubectl", [says("")]]], target)[:verdict] == :unknown
  assert includes(
    asked([["kubectl", [says(line_break)]]], target)[:why],
    "empty answer"
  )
  assert asked([["kubectl", [hangs]]], target)[:verdict] == :unknown
  assert includes(asked([["kubectl", [hangs]]], target)[:why], "within 60s")
  assert asked([["kubectl", [says("oops")]]], target)[:verdict] == :unknown
  assert asked([], target)[:final]
  assert asked([["kubectl", [doc({})]]], target)[:verdict] == :unknown
end

test "a process: ended after it was seen, unknown when it never was, and a reused number is an end"
  w = fake([["ps", [alive("A"), alive("A"), ps([])]]])
  o = on_wait(w, ["pid:77"])
  assert o[:status] == 0
  assert heard(w, "runs since Mon Dec A 00:00:00 2026") == 1
  assert starts_with?(o[:line], "done: pid:77: process 77 has ended")
  assert (w.now)() == 60000
  assert on_wait(fake([["ps", [ps([])]]]), ["pid:77"])[:status] == 2
  again = on_wait(fake([["ps", [alive("A"), alive("B")]]]), ["pid:77"])
  assert includes(again[:line], "another process")
  assert get(
    on_wait(
      fake([["ps", [alive("A"), ps(["   77 Mon Dec A 00:00:00 2026 Z"])]]]),
      ["pid:77"]
    ),
    :status
  ) == 0
end

test "a process: an answer that leaves out process 1 is no answer, so nothing has ended"
  w = fake([["ps", [alive("A"), says(unlines(["  PID"])), alive("A")]]])
  o = on_wait(w, %w[--timeout-s 90 pid:77])
  assert o[:status] == 1
  assert heard(w, "does not even name process 1") == 1
end

test "a process: an unreadable look between two others does not forget when it started"
  o = on_wait(fake([["ps", [alive("A"), says(""), alive("B")]]]), ["pid:77"])
  assert o[:status] == 0
end

test "a file: absent and without the text are open, a file that cannot be read is said"
  w = fake(
    [
      [
        "/l",
        [
          {missing: true},
          {text: "a", age_ms: 5},
          {text: join_lines(["a", "ok 7"]), age_ms: 5}
        ]
      ]
    ]
  )
  o = on_wait(w, ["file:/l::ok"])
  assert o[:status] == 0
  assert includes(o[:line], "ok 7")
  assert heard(w, "no such file yet") == 1
  assert asked([["/l", [{why: "denied"}]]], "file:/l::ok")[:verdict] == :unknown
end

test "an unreadable answer is said at once with its count, and three in a row end the wait as not known"
  w = fake([["kubectl", [says("")]]])
  o = on_wait(w, ["gone:c/ns/configmap/x"])
  assert o[:status] == 2
  assert starts_with?(o[:line], "not known: ")
  assert includes(cell_get(w[:heard])[1], "cannot be read (1 of 3)")
  assert (w.now)() == 60000
  gone = errs(1, "Error from server (NotFound): configmaps \"x\" not found")
  back = fake([["kubectl", [says(""), says(""), gone]]])
  assert on_wait(back, ["gone:c/ns/configmap/x"])[:status] == 0
end

test "an answer that asking again cannot mend ends the wait at once"
  w = fake([["kubectl", [errs(1, "Error from server (Forbidden): no")]]])
  assert on_wait(w, ["gone:c/ns/configmap/x"])[:status] == 2
  assert (w.now)() == 0
end

test "a wait shows a sign of life while nothing changes, and ends at its time with the last answer"
  w = fake([["ps", [alive("A")]]])
  o = on_wait(w, %w[--timeout-s 600 --beat-s 120 pid:77])
  assert o[:status] == 1
  assert (w.now)() == 600_000
  assert includes(o[:line], "not within 10m 00s; last answer: pid:77")
  assert heard(w, "waiting: pid:77") == 6
  assert heard(
    w,
    "waiting for pid:77; a look every 30s, until 1970-01-01T00:10:00Z"
  ) == 1
end

test "an age that grows at every look is told and is no news"
  w = fake(
    [
      [
        "/l",
        [
          {text: "a", age_ms: 1000},
          {text: "a", age_ms: 31000},
          {text: "a", age_ms: 61000}
        ]
      ]
    ]
  )
  o = on_wait(w, %w[--timeout-s 90 file:/l::ok])
  assert heard(w, "waiting: file:/l::ok") == 1
  assert includes(o[:line], "last written")
end

test "a wait does not look less often than its beat and never pauses past its end"
  w = fake([["ps", [alive("A")]]])
  on_wait(w, %w[--timeout-s 100 --every-s 3600 --beat-s 60 pid:77])
  assert (w.now)() == 100_000
  assert heard(w, "waiting: pid:77") == 2
end

test "a wait of hundreds of looks keeps going"
  w = fake([["ps", [alive("A")]]])
  assert on_wait(w, %w[--timeout-s 300 --every-s 1 pid:77])[:status] == 1
end

test "time that runs out on an unreadable answer or on no checks at all is not known"
  dark = fake([["ps", [alive("A"), says("")]]])
  assert on_wait(dark, %w[--timeout-s 30 pid:77])[:status] == 2
  none = fake(commit_rows([], [], []))
  assert on_wait(none, ["--timeout-s", "60", "checks:a/b@#{SHA}"])[:status] == 2
end

test "all targets: each must be done, one failed ends it; the first: one done is enough and a failed one is not"
  log = ["/l", [{missing: true}]]
  closed = ["/pulls/1", [pull(false, "closed")]]
  merged = ["/pulls/2", [pull(false, "open"), pull(true, "closed")]]
  words = ["merged:a/b#1", "merged:a/b#2"]
  assert on_wait(fake([closed, merged]), words)[:status] == 1
  first_one = on_wait(fake([closed, merged]), append(["--first"], words))
  assert first_one[:status] == 0
  assert includes(first_one[:line], "merged:a/b#2")
  assert get(
    on_wait(fake([closed]), ["--first", "merged:a/b#1", "merged:a/b#1"]),
    :status
  ) == 1
  half = on_wait(
    fake([merged, log]),
    ["--timeout-s", "60", "merged:a/b#2", "file:/l::x"]
  )
  assert half[:status] == 1
  assert not includes(half[:line], "merged:a/b#2")
end

test "checks: green, running, red, missing and none are five different answers"
  ok = check_run("t", "completed", "success")
  source = "checks:a/b@#{SHA}"
  over = suite("completed", "success", 1)
  assert asked(commit_rows([ok], [], [over]), source)[:verdict] == :done
  going = check_run("u", "in_progress", nil)
  r = asked(commit_rows([ok, going], [], [over]), source)
  assert r[:verdict] == :pending
  assert includes(r[:why], "u")
  bad = check_run("v", "completed", "cancelled")
  assert asked(commit_rows([ok, bad], [], [over]), source)[:verdict] == :failed
  assert asked(commit_rows([bad, going], [], [over]), source)[:verdict] ==
    :pending
  assert answer_word(asked(commit_rows([], [], []), source)) == "not known"
  green = [{name: "t", state: :green}]
  assert includes(judge_checks(green, %w[t lint], "gh")[:why], "missing: lint")
  skipped = check_run("s", "completed", "skipped")
  assert asked(commit_rows([skipped], [], [over]), source)[:verdict] == :unknown
end

test "checks: commit statuses and workflow runs count too, and other apps' idle suites do not"
  ok = check_run("t", "completed", "success")
  source = "checks:a/b@#{SHA}"
  red = {"context" => "ci", "state" => "failure"}
  assert asked(commit_rows([ok], [red], []), source)[:verdict] == :failed
  assert get(
    asked(commit_rows([ok], [assoc(red, "state", "pending")], []), source),
    :verdict
  ) == :pending
  going = suite("in_progress", nil, 1)
  assert asked(commit_rows([ok], [], [going]), source)[:verdict] == :pending
  dead = suite("completed", "startup_failure", 0)
  assert asked(commit_rows([ok], [], [dead]), source)[:verdict] == :failed
  idle = assoc(suite("queued", nil, 0), "app", {"slug" => "other"})
  assert asked(commit_rows([ok], [], [idle]), source)[:verdict] == :done
end

test "checks: fewer than GitHub counts is unknown, and every page is read"
  ok = check_run("t", "completed", "success")
  short_page = doc([{"total_count" => 2, "check_runs" => [ok]}])
  rest_rows = drop(1, commit_rows([], [], []))
  source = "checks:a/b@#{SHA}"
  assert get(
    asked(append([["/check-runs", [short_page]]], rest_rows), source),
    :verdict
  ) == :unknown
  two = doc(
    [
      {"total_count" => 2, "check_runs" => [ok]},
      {"total_count" => 2, "check_runs" => [check_run("u", "queued", nil)]}
    ]
  )
  assert asked(append([["/check-runs", [two]]], rest_rows), source)[:verdict] ==
    :pending
end

test "a wait for checks looks twice, so a check that starts late is not missed"
  ok = check_run("t", "completed", "success")
  late = check_run("u", "completed", "failure")
  rows = append(
    [
      [
        "/check-runs",
        [page("check_runs", [ok]), page("check_runs", [ok, late])]
      ]
    ],
    drop(1, commit_rows([], [], []))
  )
  w = fake(rows)
  assert on_wait(w, ["checks:a/b@#{SHA}"])[:status] == 1
  assert heard(w, "done once, one more look") == 1
end

test "a pull request: open and closed are not merged, another head is a failure"
  assert get(
    asked([["/pulls/1", [pull(false, "open")]]], "merged:a/b#1"),
    :verdict
  ) == :pending
  assert get(
    asked([["/pulls/1", [pull(false, "closed")]]], "merged:a/b#1"),
    :verdict
  ) == :failed
  r = asked([["/pulls/1", [pull(true, "closed")]]], "merged:a/b#1@0123456")
  assert r[:verdict] == :done
  assert includes(r[:why], "head 01234567")
  assert get(
    asked([["/pulls/1", [pull(true, "closed")]]], "merged:a/b#1@#{HEAD}"),
    :verdict
  ) == :failed
  assert get(
    asked([["/pulls/1", [doc({"message" => "x"})]]], "merged:a/b#1"),
    :verdict
  ) == :unknown
end

test "a pull request with its checks: merged and green, a needed check missing, an unreadable list"
  ok = check_run("t", "completed", "success")
  rows = fn(needs, rules)
    append(
      [
        ["/pulls/1", [pull(true, "closed")]],
        ["/rules/branches/main", [rules]],
        ["/branches/main", [branch_needs(needs)]]
      ],
      commit_rows([ok], [], [])
    )
  end
  good = asked(rows(["t"], doc([])), "pr:a/b#1")
  assert good[:verdict] == :done
  assert includes(good[:why], "1 required, 0 missing")
  assert answer_word(asked(rows(%w[t lint], doc([])), "pr:a/b#1")) == "no"
  rule = {"parameters" => {"required_status_checks" => [{"context" => "scan"}]}}
  assert includes(
    asked(rows([], doc([rule])), "pr:a/b#1")[:why],
    "missing: scan"
  )
  plan = errs(1, "gh: Upgrade to GitHub Pro or make it public (HTTP 403)")
  assert includes(asked(rows([], plan), "pr:a/b#1")[:why], "requires none")
  assert asked(rows([], errs(1, "gh: no (HTTP 500)")), "pr:a/b#1")[:verdict] ==
    :unknown
end

test "on a branch: the remote's head and GitHub's comparison decide, a silent remote does not"
  word = "on:a/b/main@#{SHA}"
  remote = (sha) -> says(unlines(["#{sha}\tHEAD", "#{sha}\trefs/heads/main"]))
  compare_with = fn(status)
    [
      ["ls-remote", [remote(HEAD)]],
      ["/compare/", [doc({"status" => status, "ahead_by" => 2})]]
    ]
  end
  assert asked([["ls-remote", [remote(SHA)]]], word)[:verdict] == :done
  assert asked(compare_with("ahead"), word)[:verdict] == :done
  assert answer_word(asked(compare_with("diverged"), word)) == "no"
  assert answer_word(asked(compare_with("behind"), word)) == "no"
  assert asked([["ls-remote", [says("")]]], word)[:verdict] == :unknown
  other = asked([["ls-remote", [says(unlines(["#{SHA}\tHEAD"]))]]], word)
  assert other[:verdict] == :unknown
  assert includes(other[:why], "no branch main")
  lost = fn(commit)
    [
      ["ls-remote", [remote(HEAD)]],
      ["/compare/", [errs(1, "gh: Not Found (HTTP 404)")]],
      ["/commits/", [commit]]
    ]
  end
  hidden = errs(1, "gh: Not Found (HTTP 404)")
  assert asked(lost(hidden), word)[:verdict] == :unknown
  never = errs(1, "gh: No commit found for SHA: x (HTTP 422)")
  unpushed = asked(lost(never), word)
  assert answer_word(unpushed) == "no"
  assert includes(unpushed[:why], "not at the remote at all")
end

test "Argo CD: only objects to be removed out of step is done, and they are named"
  a = app(SHA, "OutOfSync", "Healthy", [leaving_object])
  r = judge_argocd(a, SHA, "k")
  assert r[:verdict] == :done
  assert includes(r[:why], "only to be removed: ConfigMap/old")
  b = app(SHA, "OutOfSync", "Healthy", [leaving_object, lagging_object])
  s = judge_argocd(b, SHA, "k")
  assert s[:verdict] == :pending
  assert includes(s[:why], "out of step: Deployment/web")
  hook = {
    "kind" => "Policy",
    "name" => "h",
    "hook" => true,
    "requiresPruning" => true
  }
  c = judge_argocd(app(SHA, "Synced", "Healthy", [hook]), SHA, "k")
  assert includes(c[:why], "nothing out of step")
end

test "Argo CD: another revision, poor health and a running operation are open"
  assert get(
    judge_argocd(app(HEAD, "Synced", "Healthy", []), "1234567", "k"),
    :verdict
  ) == :pending
  assert judge_argocd(app(SHA, "Synced", "Degraded", []), SHA, "k")[:verdict] ==
    :pending
  assert get(
    judge_argocd(app(SHA, "OutOfSync", "Healthy", []), SHA, "k"),
    :verdict
  ) == :pending
  going = json_read(
    replace(
      json_stringify(app(SHA, "Synced", "Healthy", [])),
      "Succeeded",
      "Running"
    )
  )
  assert judge_argocd(going, SHA, "k")[:verdict] == :pending
  broken = json_read(
    replace(
      json_stringify(app(SHA, "OutOfSync", "Healthy", [lagging_object])),
      "Succeeded",
      "Failed"
    )
  )
  assert judge_argocd(broken, SHA, "k")[:verdict] == :failed
end

test "Argo CD: a revision that was applied and replaced, and a comparison that fails, are not known"
  passed = judge_argocd(app(HEAD, "Synced", "Healthy", []), SHA, "k")
  assert passed[:verdict] == :unknown
  assert passed[:final]
  assert judge_argocd(app(SHA, "Unknown", "Healthy", []), SHA, "k")[:verdict] ==
    :unknown
  torn = app(SHA, "Synced", "Healthy", [])
  status = assoc(
    torn["status"],
    "conditions",
    [{"type" => "ComparisonError", "message" => "no repo"}]
  )
  assert judge_argocd(assoc(torn, "status", status), SHA, "k")[:verdict] ==
    :unknown
end

test "an image is found with or without its digest, a longer tag is another image, and the others are named"
  a = app(SHA, "Synced", "Healthy", [])
  r = judge_image(a, "r/i:1", "k")
  assert r[:verdict] == :done
  assert includes(r[:why], "also: r/i:2")
  assert judge_image(a, "r/i:1@sha256:aa", "k")[:verdict] == :done
  assert judge_image(a, "r/i:1@sha256:a", "k")[:verdict] == :pending
  assert judge_image(a, "r/i", "k")[:verdict] == :pending
  assert judge_image({}, "r/i:1", "k")[:verdict] == :unknown
end

test "a condition: True for this generation is done, an old one is open, a failed Job never completes"
  ready = fn(status, seen)
    {
      "metadata" => {"generation" => 2},
      "status" => {
        "observedGeneration" => seen,
        "conditions" => [{"type" => "Ready", "status" => status}]
      }
    }
  end
  assert judge_condition(ready("True", 2), "Ready", "k")[:verdict] == :done
  assert judge_condition(ready("True", 1), "Ready", "k")[:verdict] == :pending
  assert judge_condition(ready("False", 2), "Ready", "k")[:verdict] == :pending
  assert includes(
    judge_condition(ready("True", 2), "Raedy", "k")[:why],
    "it has: Ready"
  )
  job = {
    "kind" => "Job",
    "status" => {"conditions" => [{"type" => "Failed", "status" => "True"}]}
  }
  assert judge_condition(job, "Complete", "k")[:verdict] == :failed
  assert judge_condition(job, "Failed", "k")[:verdict] == :done
end

test "gone: only the cluster's NotFound says so; an object on its way out still stands"
  word = "gone:c/ns/configmap/x"
  lost = errs(1, "Error from server (NotFound): configmaps \"x\" not found")
  assert asked([["kubectl", [lost]]], word)[:verdict] == :done
  going = {
    "metadata" => {
      "name" => "x",
      "deletionTimestamp" => "T",
      "finalizers" => ["f"]
    }
  }
  r = asked([["kubectl", [doc(going)]]], word)
  assert answer_word(r) == "no"
  assert includes(r[:why], "held by f")
  kind = errs(1, "error: the server doesn't have a resource type \"configmap\"")
  assert asked([["kubectl", [kind]]], word)[:verdict] == :unknown
end

test "state: a no decides before a not known, and each line carries its source and time"
  lost = errs(1, "Error from server (NotFound): x")
  rows = [
    ["configmap a", [lost]],
    ["configmap b", [doc({"metadata" => {"name" => "b"}})]],
    ["configmap c", [says("")]]
  ]
  run_state_of = fn(names)
    door(fake(rows), "state", map((n) -> "gone:c/ns/configmap/#{n}", names))
  end
  yes = run_state_of(["a"])
  assert yes[:status] == 0
  assert includes(
    yes[:line],
    "(kubectl c/ns get configmap a, 1970-01-01T00:00:00Z)"
  )
  assert run_state_of(%w[a c])[:status] == 2
  assert run_state_of(%w[a b c])[:status] == 1
  assert size(lines(run_state_of(%w[a b c])[:line])) == 3
end

test "each reader passes on that its source did not answer, whichever of its questions it was"
  down = errs(1, "")
  quiet = commit_rows([], [], [])
  source = "checks:a/b@#{SHA}"
  each = fn(n)
    append(take(n, quiet), [[first(quiet[n]), [down]]], drop(n + 1, quiet))
  end
  assert every?(
    (n) -> asked(each(n), source)[:verdict] == :unknown,
    range(0, 3)
  )
  assert includes(asked(each(0), source)[:why], "exit 1 and no word why")
  dark = [["kubectl", [down]], ["gh api", [down]]]
  words_of = [
    "argocd:c/ns/app",
    "image:c/ns/app@r/i:1",
    "condition:c/ns/job/x=Complete",
    "gone:c/ns/job/x",
    "merged:a/b#1",
    "pr:a/b#1"
  ]
  assert every?((w) -> asked(dark, w)[:verdict] == :unknown, words_of)
  no_branch = [["/pulls/1", [pull(true, "closed")]], ["/branches/main", [down]]]
  assert asked(no_branch, "pr:a/b#1")[:verdict] == :unknown
  headless = [["/pulls/1", [doc({"message" => "x"})]]]
  assert asked(headless, "pr:a/b#1")[:verdict] == :unknown
  odd = [["ls-remote", [says(unlines(["warning: x"]))]]]
  assert asked(odd, "on:a/b/main@#{SHA}")[:verdict] == :unknown
  vague = [
    ["ls-remote", [says(unlines(["#{HEAD}\trefs/heads/main"]))]],
    ["/compare/", [doc({"status" => "new"})]]
  ]
  assert asked(vague, "on:a/b/main@#{SHA}")[:verdict] == :unknown
end

test "a reader that breaks on an answer says that it was not understood"
  w = assoc(fake([]), :file, (_p) -> raise(:odd, "broken"))
  r = read(w, parse("file:/l::x"), nil)
  assert r[:verdict] == :unknown
  assert includes(r[:why], "could not be understood: broken")
end

test "a verdict has one word for a reader, and an unknown one says so"
  assert map(verdict_word, %i[unknown done failed]) ==
    ["not known", "done", "failed"]
end

test "unknown"
  assert unknown("x", "ps", true) ==
    {verdict: :unknown, why: "x", source: "ps", final: true}
  assert unread("x", "ps") == unknown("x", "ps", false)
end

test "the cluster's answers reach their judges"
  healthy = [
    [
      "get applications.argoproj.io app",
      [doc(app(SHA, "Synced", "Healthy", []))]
    ]
  ]
  assert asked(healthy, "argocd:c/ns/app@#{SHA}")[:verdict] == :done
  assert asked(healthy, "argocd:c/ns/app")[:verdict] == :done
  assert asked(healthy, "image:c/ns/app@r/i:1")[:verdict] == :done
  complete = {
    "type" => "Complete",
    "status" => "True",
    "observedGeneration" => 1
  }
  job = {
    "metadata" => {"generation" => 2},
    "status" => {"conditions" => [complete]}
  }
  word = "condition:c/ns/job/x=Complete"
  assert asked([["get job x", [doc(job)]]], word)[:verdict] == :pending
  lost = errs(1, "Error from server (NotFound): jobs \"x\" not found")
  assert asked([["get job x", [lost]]], word)[:verdict] == :pending
end

test "a long list of names is cut and says how many more; a green commit status counts"
  assert some_of(%w[a b c d e f g h]) == "a, b, c, d, e, f and 2 more"
  green = {"context" => "ci", "state" => "success"}
  assert asked(commit_rows([], [green], []), "checks:a/b@#{SHA}")[:verdict] ==
    :done
end

test "the last line of a wait is one line, whatever the source wrote"
  w = fake([["/l", [{text: "ok\tthen\r", age_ms: 1}]]])
  assert size(lines(on_wait(w, ["file:/l::ok"])[:line])) == 1
end

test "the host: a running process is never called ended, a missing file is missing, a directory cannot be read", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  w = host
  first_process = read(w, parse("pid:1"), nil)
  assert member?(first_process[:verdict], %i[pending unknown])
  if first_process[:verdict] == :pending
    assert size(words(first_process[:seen])) == 5
  end
  assert read(w, parse("file:/no/such/file::x"), nil)[:verdict] == :pending
  assert read(w, parse("file:/::x"), nil)[:verdict] == :unknown
  assert (w.run)(1000, %w[echo hi]).stdout == unlines(["hi"])
end

test "sql: a query that only reads answers by its first value, and the second says more"
  told = (row) -> asked([["duckdb", [row]]], "sql:select a from b")
  assert told(says("true|9 of 10"))[:verdict] == :done
  assert told(says("true|9 of 10"))[:why] == "the query answers true: 9 of 10"
  assert told(says("false"))[:verdict] == :pending
  assert told(says("null|too few"))[:verdict] == :unknown
  assert told(says("7"))[:verdict] == :unknown
  assert told(errs(1, "Catalog Error: no b"))[:verdict] == :unknown
end

test "sql: one statement that reads, and nothing else, is a target"
  assert parse("sql:with a as (select 1) select true")[:problem].nil?
  assert parse("sql:SELECT true")[:problem].nil?
  refused = [
    "sql:copy a to 'b'",
    "sql:select 1; drop table a",
    "sql:selected",
    "sql:select"
  ]
  assert every(
    (w) -> includes(parse(w)[:problem] or "", "sql:SELECT ..."),
    refused
  )
end
