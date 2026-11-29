## Phase 1 Full 36-Resource 8-Worker HTTP API (`ReadFiles` + `Modb.with_shared_lock_preverified`).
module FullCorpusApi
use Api
use Modb
use Modb.Errors{ModbError}
use Modb.Fts

struct HealthStatus
  status: Text
  comm_txid: Int
  fts_txid: Int
  fts_docs: Int
end

struct CommentaryPayload
  key: Text
  bytes: Int
  json_raw: Text
end

struct SearchOut
  query: Text
  mode: Text
  returned: Int
  hits: List(Fts.SearchHit)
end

enum ApiError
  KeyNotFound(key: Text)
  StorageFailed(message: Text)
end

api
  port 18092

  get "/health" get_health
  get "/commentary/:key" get_commentary
  get "/search" search_corpus

  status KeyNotFound(_) = 404
  status StorageFailed(_) = 500
end

fn comm_path() : Text
  "full-corpus-comm.modb"
end

fn fts_path() : Text
  "full-corpus-fts.modb"
end

fn wrap_modb(err: ModbError) : ApiError
  StorageFailed(message: err.to_text)
end

fn wrap_fts(err: Fts.FtsError) : ApiError
  StorageFailed(message: err.to_text)
end

fn decode_param(raw: Text) : Text
  Api.percent_decode(raw, false) or raw
end

fn get_health(rf: ReadFiles) : Result(HealthStatus, ApiError)
  ctx = try Modb.with_shared_lock_preverified(rf, comm_path(), wrap_modb, fn(s)
    Ok(Modb.txid(s))
  end)
  (ftx, fdocs) = try Modb.with_shared_lock_preverified(rf, fts_path(), wrap_modb, fn(s)
    st = try Fts.stats(s, Fts.index("corpus")).map_error(wrap_fts)
    Ok((Modb.txid(s), st.doc_count))
  end)
  Ok(HealthStatus(status: "ok", comm_txid: ctx, fts_txid: ftx, fts_docs: fdocs))
end

fn get_commentary(rf: ReadFiles, key: Text) : Result(CommentaryPayload, ApiError)
  k = decode_param(key)
  Modb.with_shared_lock_preverified(
    rf,
    comm_path(),
    wrap_modb,
    fn(s)
      raw_opt = try Modb.get(s, "commentary", k.bytes).map_error(wrap_modb)
      bs = try raw_opt.or_fail(KeyNotFound(key: k))
      txt = bs.decode_utf8 or ""
      Ok(CommentaryPayload(key: k, bytes: bs.size, json_raw: txt))
    end
  )
end

fn search_corpus(
  rf: ReadFiles,
  q: Text,
  limit: Option(Int),
  mode: Option(Text),
  scope: Option(Text)
) : Result(SearchOut, ApiError)
  cap = limit or 20
  f_idx = Fts.index("corpus")
  opts = Fts.SearchOptions(limit: cap, prefix_last_term?: false, required_scope: scope)
  (smode, mode_label) = case mode
    Some("and"): (Fts.MatchAnd, "and")
    Some(_) | None: (Fts.MatchOr, "or")
  end
  Modb.with_shared_lock_preverified(
    rf,
    fts_path(),
    wrap_modb,
    fn(s)
      hits = try Fts.search_v2(s, f_idx, q, opts, smode).map_error(wrap_fts)
      Ok(SearchOut(query: q, mode: mode_label, returned: hits.size, hits: hits))
    end
  )
end

fn main(console: Console) : Int
  console.print("Start with: mo serve --workers 8 --data .cache/bench bench/full-corpus-api.mo")
  0
end
