@moduledoc """
notice: one line to a session or a helper at the moment a dear case begins: an answer over the limit, or a wait that lost a large context from the cache.

It is a `PostToolUse` hook of Claude Code: the event comes on standard input,
and the line goes back as added context, at most 40 tokens, once for each
case. The limits are those of `shinchoku/tokens`. It never stops a tool: an
event or a transcript it cannot read is answered with nothing.

    large_line(15000) #=> "Large answer: 15k tokens, read again at every later call. Filter at the source; the whole into a file."
"""

use("kazu", [:round_to])
use("moji", %i[pad_left size])
use("retsu", %i[is_empty last])
use("settei", %i[merge resolve])
use("shinchoku/tokens", %i[defaults short_count])
use("shisutemu", [:stdout_of])

TAIL_BYTES = 262_144

def large_line(tok)
  "Large answer: #{short_count(tok)} tokens, read again at every later call. Filter at the source; the whole into a file."
end

def wait_line(minutes, context)
  "This wait of #{minutes} min lost #{short_count(context)} of context from the cache; it is paid again now. Wait in pieces under 5 min."
end

@doc """
transcript_of: the transcript the event speaks for: a helper's own when it names one, else the session's.

    transcript_of({"transcript_path" => "/p/s.jsonl", "agent_id" => "a1"}) #=> "/p/s/subagents/agent-a1.jsonl"
"""
def transcript_of(event)
  path = event["transcript_path"] or ""
  if event["agent_id"].nil?
    path
  else
    "#{replace(path, ".jsonl", "")}/subagents/agent-#{event["agent_id"]}.jsonl"
  end
end

@doc """
last_usage: the id and the usage of the last message in the end of a transcript, or nil.
"""
def last_usage(text)
  said = filter(
    fn(l)
      starts_with?(l, "{") and
        contains?(l, "\"type\":\"assistant\"") and
        contains?(l, "\"cache_read_input_tokens\"")
    end,
    split(text, line_break)
  )
  if not is_empty(said)
    json_read(last(said))["message"]
  end
end

@doc """
answer_tokens: the size of an answer in the event. A shell answer is not counted: Claude Code writes a long one into a file by itself. A picture is not counted either.
"""
def answer_tokens(s, event)
  said = event["tool_response"]
  if said.nil? or event["tool_name"] == "Bash"
    0
  else
    text = json_stringify(said)
    if contains?(text, "\"type\":\"image\"")
      0
    else
      size(text) / s["tokens_chars_each"]
    end
  end
end

@doc """
wait_case: the wait of the event as {key, line} when it outlived the cache of a large context, or nil. A context kept for an hour is lost after an hour.
"""
def wait_case(s, event, tail)
  waited = event["duration_ms"] or 0
  if waited >= s["tokens_wait_s"] * 1000
    message = last_usage(tail(transcript_of(event)))
    if message != nil
      u = message["usage"]
      context = (u["input_tokens"] or 0) +
        (u["cache_creation_input_tokens"] or 0) +
        (u["cache_read_input_tokens"] or 0)
      hour = (u["cache_creation"] or {})["ephemeral_1h_input_tokens"] or 0
      if context >= s["tokens_wait_context"] and
          (hour == 0 or waited >= 3_600_000)
        {
          key: "wait-#{message["id"]}",
          line: wait_line(round_to(waited / 60000, 0), context)
        }
      end
    end
  end
end

@doc """
large_case: the answer of the event as {key, line} when it is over the limit, or nil.
"""
def large_case(s, event)
  tok = answer_tokens(s, event)
  if tok >= s["tokens_large"]
    {key: "large-#{event["tool_use_id"]}", line: large_line(tok)}
  end
end

@doc """
once: whether a case is new; its key is kept under the state directory.
"""
def once(dir, key)
  path = path_join(dir, key)
  if path_exists(path)
    false
  else
    mkdir_p(dir)
    write_file(path, "")
    true
  end
end

@doc """
notice: the answer of the hook to an event: a line as added context when a case begins, else nothing.
"""
def notice(world, text)
  event = json_read(text)
  case_now = large_case(world.settings, event) or
    wait_case(world.settings, event, world.tail)
  if case_now != nil and once(world.told, case_now[:key])
    json_stringify(
      {
        "hookSpecificOutput" => {
          "hookEventName" => "PostToolUse",
          "additionalContext" => case_now[:line]
        }
      }
    )
  end
end

@doc """
host: the world of this machine.
"""
def host()
  {
    settings: resolve("shinchoku", defaults, nil, (n) -> getenv(n)),
    told: path_join(
      getenv("XDG_STATE_HOME", path_join(getenv("HOME", "/"), ".local/state")),
      "shinchoku/told"
    ),
    event: () -> read_file("/dev/stdin"),
    tail: (path) -> stdout_of(exec_capture("tail", "-c", "#{TAIL_BYTES}", path))
  }
end

@doc """
door: `shinchoku notice` with its words, the event read from the world; always exit 0, and nothing said when it cannot be read.

    door({}, []) #=> {status: 0}
"""
def door(world, args)
  line = if args == ["--help"]
    "usage: shinchoku notice, with an event of a PostToolUse hook on standard input"
  else
    notice(world, (world.event)())
  end
  if line.nil?
    {status: 0}
  else
    {status: 0, line:}
  end
rescue _
  {status: 0}
end

def staged(usage)
  dir = temp_dir("notice")
  path = path_join(dir, "s.jsonl")
  message = {
    "type" => "assistant",
    "message" => {"id" => "m1", "usage" => usage}
  }
  mkdir_p(path_join(dir, "s/subagents"))
  body = unlines([json_stringify(message), "{\"type\":\"attachment\"}"])
  write_file(path, body)
  write_file(path_join(dir, "s/subagents/agent-a1.jsonl"), body)
  merge(host, {settings: defaults, told: path_join(dir, "told"), path:})
end

def event_of(world, fields)
  json_stringify(
    merge(
      {
        "hook_event_name" => "PostToolUse",
        "transcript_path" => world[:path],
        "tool_name" => "Bash",
        "tool_use_id" => "u1",
        "tool_response" => {"stdout" => "ok"}
      },
      fields
    )
  )
end

def line_of(world, fields)
  answer = door(assoc(world, :event, () -> event_of(world, fields)), [])
  if answer[:line] != nil
    json_read(answer[:line])["hookSpecificOutput"]["additionalContext"]
  end
end

FIVE = {"cache_read_input_tokens" => 566_000, "input_tokens" => 2}

test "the hook speaks once per case and never more than forty tokens", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  w = staged(FIVE)
  said = line_of(w, {"duration_ms" => 420_000})
  assert starts_with?(said, "This wait of 7 min lost 566k of context")
  assert size(said) <= 160
  assert line_of(w, {"duration_ms" => 420_000}).nil?
  big = {
    "tool_name" => "Read",
    "tool_response" => {"file" => {"content" => pad_left("", 48000, "x")}}
  }
  assert starts_with?(line_of(w, big), "Large answer: 12k tokens")
  assert size(large_line(999_000)) <= 160
  assert line_of(w, big).nil?
  assert starts_with?(
    line_of(w, merge(big, {"tool_use_id" => "u2"})),
    "Large answer"
  )
end

test "a helper is judged by its own transcript, and a small context, a short wait or one inside the hour says nothing", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  long = {"duration_ms" => 300_000}
  assert line_of(staged(FIVE), merge(long, {"agent_id" => "a1"})) != nil
  assert line_of(staged(FIVE), merge(long, {"agent_id" => "a2"})).nil?
  assert line_of(staged(FIVE), {"duration_ms" => 299_999}).nil?
  assert line_of(staged(FIVE), {}).nil?
  assert line_of(staged({"input_tokens" => 39999}), long).nil?
  hour = merge(FIVE, {"cache_creation" => {"ephemeral_1h_input_tokens" => 9}})
  assert line_of(staged(hour), long).nil?
  assert line_of(staged(hour), {"duration_ms" => 3_600_000}) != nil
end

test "a shell answer and a picture are not large answers, and what cannot be read is answered with nothing", {
  kind: :integration,
  allow: %i[clock environment filesystem process]
}
  w = staged(FIVE)
  long = pad_left("", 48000, "x")
  assert line_of(w, {"tool_response" => {"stdout" => long}}).nil?
  assert line_of(
    w,
    {
      "tool_name" => "Read",
      "tool_response" => {"type" => "image", "data" => long}
    }
  ).nil?
  assert door(assoc(w, :event, () -> ""), []) == {status: 0}
  assert starts_with?(door(w, ["--help"])[:line], "usage: ")
  assert door(assoc(w, :event, () -> "[]"), []) == {status: 0}
  assert line_of(
    assoc(w, :path, "/no/such.jsonl"),
    {"duration_ms" => 420_000}
  ).nil?
end

test "transcript_of"
  assert transcript_of(
    {"transcript_path" => "/p/s.jsonl", "agent_id" => "a1"}
  ) == "/p/s/subagents/agent-a1.jsonl"
end
