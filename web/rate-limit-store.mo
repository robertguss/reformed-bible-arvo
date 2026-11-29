## Isolated MoDB rate-limit persistence bridge (`data/rate-limits.modb`).
## Kept separate from `use Arvo.RateLimit` to avoid leaf module name collision (`E0038`).
module Web.RateLimitStore
expose check_specs,
prune_expired
use Arvo.Modb.RateLimit

fn ensure_folder(files: Files, dir: Text) : Result(Unit, Text)
  return Ok(Unit) if files.read_only.exists?(dir)
  case files.make_folder(dir)
    Ok(_): Ok(Unit)
    Error(e):
      if files.read_only.exists?(dir): Ok(Unit) else: Error("failed creating '#{dir}': #{e}")
  end
end

fn ensure_parent_folder(files: Files, db_path: Text) : Result(Unit, Text)
  parts = db_path.split("/")
  return Ok(Unit) if parts.size <= 1
  parent_segs = parts.take(parts.size - 1)
  var prefix = if db_path.starts_with?("/"): "/" else: ""
  for seg in parent_segs
    if not seg.empty?
      prefix = if prefix.empty?
        seg
      else if prefix == "/"
        "/#{seg}"
      else
        "#{prefix}/#{seg}"
      end
      try ensure_folder(files, prefix)
    end
  end
  Ok(Unit)
end

## Evaluates multiple `(namespace, max_requests, window_seconds, subject)` buckets atomically.
fn check_specs(
  files: Files,
  db_path: Text,
  clock: Clock,
  specs: List((Text, Int, Int, Text))
) : Result((Bool, Int, List((Text, Text))), Text)
  try ensure_parent_folder(files, db_path)
  RateLimit.check_specs(files, db_path, clock, specs).map_error(fn(e) "#{e}" end)
end

## Prunes expired rate-limit buckets using MoDB's O(expired) expiry index.
fn prune_expired(files: Files, db_path: Text, clock: Clock) : Result(Int, Text)
  return Ok(0) if not files.read_only.exists?(db_path)
  RateLimit.prune_expired(files, db_path, clock).map_error(fn(e) "#{e}" end)
end
