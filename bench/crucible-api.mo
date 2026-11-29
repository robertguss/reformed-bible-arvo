## Phase 0 Crucible 8-Worker HTTP API Probe (`ReadFiles` + `Modb.with_shared_lock`).
module CrucibleApi
use Api
use Modb
use Modb.Errors{ModbError}
use Modb.Fts
use Modb.Table

struct VerseRow
  translation: Text
  book: Text
  chapter: Int
  verse: Int
  text: Text
end

struct CommentaryRow
  work: Text
  book: Text
  ref: Text
  bytes: Int
  body: Text
end

struct HealthStatus
  status: Text
  kv_txid: Int
  fts_txid: Int
end

struct ChapterOut
  prefix: Text
  count: Int
  verses: List(Text)
end

struct SearchOut
  query: Text
  returned: Int
  hits: List(Fts.SearchHit)
end

enum ApiError
  KeyNotFound(key: Text)
  StorageFailed(message: Text)
end

api
  port 18091

  get "/health" get_health
  get "/verse/:key" get_verse
  get "/commentary/:key" get_commentary
  get "/chapter/:prefix" get_chapter
  get "/search" search_corpus

  status KeyNotFound(_) = 404
  status StorageFailed(_) = 500
end

fn kv_path() : Text
  "crucible-kv.modb"
end

fn fts_path() : Text
  "crucible-fts.modb"
end

fn verses_table() : Table.Table(Text, VerseRow)
  Table.text_key[VerseRow]("verses")
end

fn commentary_table() : Table.Table(Text, CommentaryRow)
  Table.text_key[CommentaryRow]("commentary")
end

fn wrap_modb(err: ModbError) : ApiError
  StorageFailed(message: err.to_text)
end

fn wrap_table(err: Table.TableError) : ApiError
  StorageFailed(message: err.to_text)
end

fn wrap_fts(err: Fts.FtsError) : ApiError
  StorageFailed(message: err.to_text)
end

fn decode_param(raw: Text) : Text
  Api.percent_decode(raw, false) or raw
end

fn get_health(rf: ReadFiles) : Result(HealthStatus, ApiError)
  kv_tx = try Modb.with_shared_lock_preverified(rf, kv_path(), wrap_modb, fn(s)
    Ok(Modb.txid(s))
  end)
  fts_tx = try Modb.with_shared_lock_preverified(rf, fts_path(), wrap_modb, fn(s)
    Ok(Modb.txid(s))
  end)
  Ok(HealthStatus(status: "ok", kv_txid: kv_tx, fts_txid: fts_tx))
end

fn get_verse(rf: ReadFiles, key: Text) : Result(VerseRow, ApiError)
  k = decode_param(key)
  tbl = verses_table()
  Modb.with_shared_lock_preverified(
    rf,
    kv_path(),
    wrap_modb,
    fn(s)
      row_opt = try Table.get(s, tbl, k).map_error(wrap_table)
      row_opt.or_fail(KeyNotFound(key: k))
    end
  )
end

fn get_commentary(rf: ReadFiles, key: Text) : Result(CommentaryRow, ApiError)
  k = decode_param(key)
  tbl = commentary_table()
  Modb.with_shared_lock_preverified(
    rf,
    kv_path(),
    wrap_modb,
    fn(s)
      row_opt = try Table.get(s, tbl, k).map_error(wrap_table)
      row_opt.or_fail(KeyNotFound(key: k))
    end
  )
end

fn get_chapter(rf: ReadFiles, prefix: Text) : Result(ChapterOut, ApiError)
  pfx = decode_param(prefix)
  Modb.with_shared_lock_preverified(
    rf,
    kv_path(),
    wrap_modb,
    fn(s)
      rows = try Modb.prefix_scan(s, "verses", pfx.bytes, 0).map_error(wrap_modb)
      keys = rows.map(fn(r) r.0.decode_utf8 or "" end)
      Ok(ChapterOut(prefix: pfx, count: rows.size, verses: keys))
    end
  )
end

fn search_corpus(rf: ReadFiles, q: Text, limit: Option(Int), mode: Option(Text)) : Result(
  SearchOut,
  ApiError
)
  cap = limit or 20
  f_idx = Fts.index("corpus")
  opts = Fts.default_search_options(cap)
  smode = case mode
    Some("and"): Fts.MatchAnd
    Some(_) | None: Fts.MatchOr
  end
  Modb.with_shared_lock_preverified(
    rf,
    fts_path(),
    wrap_modb,
    fn(s)
      hits = try Fts.search_v2(s, f_idx, q, opts, smode).map_error(wrap_fts)
      Ok(SearchOut(query: q, returned: hits.size, hits: hits))
    end
  )
end

fn main(console: Console) : Int
  console.print("Start with: mo serve --workers 8 --data .cache/bench bench/crucible-api.mo")
  0
end
