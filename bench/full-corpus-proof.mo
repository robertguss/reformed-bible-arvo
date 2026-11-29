## Phase 1 Full 36-Resource Corpus Proof (280,164 FTS docs + compressed >1KiB commentary sections)
## built cleanly with Modb.Bulk, Fts v2 streaming spill, value compression, and Modb.verify.
module FullCorpusProof
use Json
use Modb
use Modb.Bulk
use Modb.Fts

struct Manifest
  fts_doc_count: Int
  fts_parts: List(Text)
  comm_gt1k_count: Int
  comm_gt1k_parts: List(Text)
  sample_comm_keys: List(Text)
  owen_sample_key: Text
end

fn elapsed_ms(clock: Clock, start: Time) : Int
  (clock.now - start).in_milliseconds
end

fn unescape_tsv(s: Text) : Text
  if s.contains?("\\"): s.replace("\\n", "\n").replace("\\\\", "\\") else: s
end

fn file_size_bytes(files: Files, path: Text) : Result(Int, Text)
  fh = try files.open(path).map_error(fn(e) e.to_text end)
  sz = try fh.size.map_error(fn(e) e.to_text end)
  Ok(sz)
end

fn remove_if_exists(files: Files, path: Text) : Result(Unit, Text)
  if files.exists?(path)
    _ = try files.remove(path).map_error(fn(e) e.to_text end)
  end
  Ok(Unit)
end

fn parse_fts_chunk(raw: Text) : List(Fts.DocumentInput)
  var docs = []
  for line in raw.lines.drop(1)
    if not line.trim.empty?
      cols = line.split("\t")
      if cols.size >= 4
        doc_id = cols.get(0) or ""
        scope = cols.get(1) or ""
        title = unescape_tsv(cols.get(2) or "")
        body = unescape_tsv(cols.get(3) or "")
        docs = docs.append(
          Fts.DocumentInput(
            doc_id: doc_id,
            scope: scope,
            fields: [
              Fts.FieldInput(name: "title", text: title, weight: 3),
              Fts.FieldInput(name: "body", text: body, weight: 1)
            ]
          )
        )
      end
    end
  end
  docs
end

fn parse_kv_chunk(raw: Text) : List((Bytes, Bytes))
  var rows = []
  for line in raw.lines.drop(1)
    if not line.trim.empty?
      cols = line.split("\t")
      if cols.size >= 2
        k = (cols.get(0) or "").bytes
        v = unescape_tsv(cols.get(1) or "").bytes
        rows = rows.append((k, v))
      end
    end
  end
  rows
end

fn build_comm_store(
  console: Console,
  files: Files,
  clock: Clock,
  parts: List(Text),
  out_path: Text,
  compress?: Bool,
  verify?: Bool
) : Result((Int, Int, Int), Text)
  try remove_if_exists(files, out_path)
  t0 = clock.now
  opts = Bulk.BulkOptions(fill_factor_pct: 95, compress_values?: compress?)
  b0 = try Bulk.open(files, out_path, opts).map_error(fn(e) e.to_text end)
  var b_cur = try Bulk.begin_bucket(b0, "commentary").map_error(fn(e) e.to_text end)
  var rows_n = 0
  for part in parts
    raw = try files.read_text(part).map_error(fn(e) e.to_text end)
    rows = parse_kv_chunk(raw)
    rows_n += rows.size
    b_cur = try Bulk.push_sorted_batch(b_cur, rows).map_error(fn(e) e.to_text end)
  end
  b_done = try Bulk.finish_bucket(b_cur).map_error(fn(e) e.to_text end)
  committed = try Bulk.finish(b_done, 1).map_error(fn(e) e.to_text end)
  build_ms = elapsed_ms(clock, t0)
  sz = try file_size_bytes(files, out_path)
  if verify?
    db = try Modb.open_read_only(files.read_only, out_path).map_error(fn(e) e.to_text end)
    vr = try Modb.verify(db).map_error(fn(e) e.to_text end)
    if vr.live_pages + vr.freelist_chain_pages + vr.free_entries != vr.page_count
      return Error("commentary store leak detected")
    end
  end
  console.print(
    "Built #{out_path} (compress=#{compress?}): rows=#{rows_n}, pages=#{committed.total_pages}, bytes=#{sz}, build_ms=#{build_ms}"
  )
  Ok((committed.total_pages, sz, build_ms))
end

fn load_manifest(files: Files) : Result(Manifest, Text)
  m_raw = try files.read_bytes(".cache/full-stream/manifest.json").map_error(fn(e) e.to_text end)
  Json.decode[Manifest](m_raw).map_error(fn(e) "#{e}" end)
end

fn load_fts_part_docs(files: Files, fpart: Text) : Result(List(Fts.DocumentInput), Text)
  raw_txt = try files.read_text(fpart).map_error(fn(e) e.to_text end)
  Ok(parse_fts_chunk(raw_txt))
end

fn stream_fts_part(
  files: Files,
  st_in: Fts.FtsBulkStream,
  fpart: Text
) : Result((Fts.FtsBulkStream, Int), Text)
  docs = try load_fts_part_docs(files, fpart)
  var st = st_in
  var sub = []
  var total = 0
  for d in docs
    sub = sub.append(d)
    total += 1
    if sub.size >= 2500
      st = try Fts.push_bulk_chunk(st, sub).map_error(fn(e) Fts.to_text(e) end)
      sub = []
    end
  end
  if not sub.empty?
    st = try Fts.push_bulk_chunk(st, sub).map_error(fn(e) Fts.to_text(e) end)
  end
  Ok((st, total))
end

fn verify_fts_store(
  files: Files,
  fts_path: Text,
  clock: Clock
) : Result((Int, Int, Int), Text)
  t_ver = clock.now
  db_strict = try Modb.open_read_only(files.read_only, fts_path).map_error(fn(e) e.to_text end)
  vr = try Modb.verify(db_strict).map_error(fn(e) e.to_text end)
  verify_ms = elapsed_ms(clock, t_ver)
  if vr.live_pages + vr.freelist_chain_pages + vr.free_entries != vr.page_count
    return Error("full corpus FTS leak detected by Modb.verify")
  end
  Ok((verify_ms, vr.live_pages, vr.page_count))
end

fn run_raw_compare(console: Console, files: Files, clock: Clock) : Result(Json, Text)
  m = try load_manifest(files)
  raw_path = ".cache/bench/full-corpus-comm-raw.modb"
  (raw_pages, raw_bytes, raw_ms) = try build_comm_store(
    console,
    files,
    clock,
    m.comm_gt1k_parts,
    raw_path,
    false,
    false
  )
  try remove_if_exists(files, raw_path)
  Ok(
    Json.Object({
      "raw_comm_pages": Json.int(raw_pages),
      "raw_comm_bytes": Json.int(raw_bytes),
      "raw_comm_ms": Json.int(raw_ms)
    })
  )
end

fn run_full_proof(console: Console, files: Files, clock: Clock) : Result(Json, Text)
  m = try load_manifest(files)

  console.print(
    "=== Full 36-Resource Pure MoDB Proof: #{m.fts_doc_count} FTS docs, #{m.comm_gt1k_count} >1KiB commentary sections ==="
  )

  ## 1. Build compressed >1KiB commentary store cleanly.
  comm_path = ".cache/bench/full-corpus-comm.modb"
  (comp_pages, comp_bytes, comm_ms) = try build_comm_store(
    console,
    files,
    clock,
    m.comm_gt1k_parts,
    comm_path,
    true,
    true
  )

  ## 2. Stream all 280,164 docs via 128-partition Fts.begin_bulk_stream / finish_bulk_stream.
  fts_path = ".cache/bench/full-corpus-fts.modb"
  try remove_if_exists(files, fts_path)
  f_idx = Fts.index("corpus")

  t_fts = clock.now
  b0 = try Bulk.open(files, fts_path, Bulk.default_options()).map_error(fn(e) e.to_text end)
  var st = try Fts.begin_bulk_stream(files, b0, f_idx, ".cache/bench/full_spill").map_error(fn(e)
    Fts.to_text(e)
  end)

  var part_i = 0
  var pushed = 0
  for fpart in m.fts_parts
    part_i += 1
    (next_st, n_added) = try stream_fts_part(files, st, fpart)
    st = next_st
    pushed += n_added
    if part_i % 7 == 0 or part_i == m.fts_parts.size
      console.print("  streamed part #{part_i}/#{m.fts_parts.size}: #{pushed} docs (#{elapsed_ms(clock, t_fts)} ms)")
    end
  end

  (b1, fst) = try Fts.finish_bulk_stream(st).map_error(fn(e) Fts.to_text(e) end)
  console.print("  partitions merged (#{fst.doc_count} docs, #{elapsed_ms(clock, t_fts)} ms); syncing MetaPage...")
  committed_fts = try Bulk.finish(b1, 1).map_error(fn(e) e.to_text end)
  fts_build_ms = elapsed_ms(clock, t_fts)
  fts_bytes = try file_size_bytes(files, fts_path)
  console.print(
    "FTS v2 full corpus built: docs=#{fst.doc_count}, tokens=#{fst.total_tokens}, pages=#{committed_fts
      .total_pages}, bytes=#{fts_bytes}, build_ms=#{fts_build_ms}"
  )

  ## 3. Strict cryptographic verify on full-corpus-fts.modb (0 leaks).
  (verify_ms, live_pages, total_pages) = try verify_fts_store(files, fts_path, clock)
  console.print("Modb.verify full FTS passed in #{verify_ms} ms (live=#{live_pages}, pages=#{total_pages})")

  ## 4. Verify Greek/Hebrew df parity & run CLI query benchmarks via open_read_only_preverified.
  db = try Modb.open_read_only_preverified(files.read_only, fts_path).map_error(fn(e) e.to_text end)
  df_checks = [
    ("αγαπη", 59),
    ("δικαιοσυνη", 32),
    ("πιστισ", 41),
    ("יהוה", 5217),
    ("חסד", 86),
    ("ברית", 138)
  ]
  var df_json = []
  for (term, expected_df) in df_checks
    got_df = try Fts.term_df(db, f_idx, term).map_error(fn(e) Fts.to_text(e) end)
    console.print("  df('#{term}') = #{got_df} (oracle=#{expected_df})")
    if got_df != expected_df
      return Error("oracle df mismatch for #{term}: got #{got_df}, expected #{expected_df}")
    end
    df_json = df_json.append(
      Json.Object({
        "term": Json.String(term),
        "df": Json.int(got_df),
        "oracle_df": Json.int(expected_df)
      })
    )
  end

  opts20 = Fts.default_search_options(20)
  q_list = [
    ("hot_god", "god", Fts.MatchOr),
    ("hot_lord", "lord", Fts.MatchOr),
    ("hot_faith", "faith", Fts.MatchOr),
    ("and_justified_faith", "justified faith", Fts.MatchAnd),
    ("phrase_in_christ_jesus", "\"in Christ Jesus\"", Fts.MatchOr),
    ("grc_agape", "ἀγάπη", Fts.MatchOr),
    ("grc_pistis", "πίστις", Fts.MatchOr),
    ("hbo_yhwh", "יְהוָה", Fts.MatchOr),
    ("hbo_hesed", "חֶסֶד", Fts.MatchOr)
  ]
  var q_json = []
  for (qname, qtext, mode) in q_list
    t_warm = clock.now
    hits = try Fts.search_v2(db, f_idx, qtext, opts20, mode).map_error(fn(e) Fts.to_text(e) end)
    first_ms = elapsed_ms(clock, t_warm)
    t5 = clock.now
    for _ in 0..5
      _ = try Fts.search_v2(db, f_idx, qtext, opts20, mode).map_error(fn(e) Fts.to_text(e) end)
    end
    warm_5x_ms = elapsed_ms(clock, t5)
    console.print("  query #{qname} (#{qtext}): first=#{first_ms} ms, warm_5x=#{warm_5x_ms} ms, returned=#{hits.size}")
    q_json = q_json.append(
      Json.Object({
        "name": Json.String(qname),
        "query": Json.String(qtext),
        "returned": Json.int(hits.size),
        "cold_ms": Json.int(first_ms),
        "warm_5x_ms": Json.int(warm_5x_ms),
        "warm_avg_ms": (warm_5x_ms.to_float / 5.0).to_json
      })
    )
  end

  Ok(
    Json.Object({
      "comm_gt1k_count": Json.int(m.comm_gt1k_count),
      "comm_compressed_pages": Json.int(comp_pages),
      "comm_compressed_bytes": Json.int(comp_bytes),
      "comm_build_ms": Json.int(comm_ms),
      "fts_doc_count": Json.int(fst.doc_count),
      "fts_total_tokens": Json.int(fst.total_tokens),
      "fts_pages": Json.int(committed_fts.total_pages),
      "fts_bytes": Json.int(fts_bytes),
      "fts_build_ms": Json.int(fts_build_ms),
      "fts_verify_ms": Json.int(verify_ms),
      "df_checks": Json.Array(df_json),
      "queries": Json.Array(q_json)
    })
  )
end

fn main(args: Args, console: Console, files: Files, clock: Clock) : Int
  mode = args.list.first or "build"
  if mode == "raw-compare"
    raw_rc = case run_raw_compare(console, files, clock)
      Ok(j):
        case files.write_text(".cache/bench/raw-comm-compare.json", "#{Json.encode(j)}\n")
          Ok(Unit): 0
          Error(e):
            console.error("failed writing raw compare json: #{e.to_text}")
            1
        end
      Error(msg):
        console.error("raw compare failed: #{msg}")
        1
    end
    return raw_rc
  end

  res = case run_full_proof(console, files, clock)
    Ok(j): j
    Error(msg):
      console.error("full proof failed: #{msg}")
      return 1
  end
  case files.write_text(".cache/bench/full-corpus-proof.json", "#{Json.encode(res)}\n")
    Ok(Unit): Unit
    Error(e):
      console.error("failed writing full proof json: #{e.to_text}")
      return 1
  end
  console.print("Wrote .cache/bench/full-corpus-proof.json cleanly.")
  0
end
