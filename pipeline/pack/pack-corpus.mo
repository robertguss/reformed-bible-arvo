## Pure-Mo Unified `corpus.modb` Packer for Phase 2 Data Factory.
## Streams all 17 KV buckets + 280,164-doc FTS v2 index via `Modb.Bulk` (`compress_values?: true`),
## enforces `Modb.verify` (0 leaks), verifies point/prefix/FTS parity across all buckets,
## and emits `dist/corpus.manifest.json` with `Modb.Export` catalog snapshot digest.
module PackCorpus

use Json
use Modb
use Modb.Bulk
use Modb.Export
use Modb.Fts

struct BucketSpec
  name: Text
  count: Int
  parts: List(Text)
end

struct PackManifest
  release: Text
  archive_sha256: Text
  bucket_order: List(Text)
  buckets: List(BucketSpec)
  fts_doc_count: Int
  fts_parts: List(Text)
  elapsed_sec: Float
end

fn elapsed_ms(clock: Clock, start: Time) : Int
  (clock.now - start).in_milliseconds
end

fn unescape_tsv(s: Text) : Text
  return s if not s.contains?("\\")
  s.split("\\\\").map(fn(part) part.replace("\\n", "\n") end).join("\\")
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

fn stream_kv_part(
  files: Files,
  b_in: Bulk.BulkBuilder,
  part_path: Text
) : Result((Bulk.BulkBuilder, Int), Text)
  raw = try files.read_text(part_path).map_error(fn(e) e.to_text end)
  var b = b_in
  var sub = []
  var total = 0
  for line in raw.lines.drop(1)
    if not line.trim.empty?
      cols = line.split("\t")
      if cols.size >= 2
        k = unescape_tsv(cols.get(0) or "").bytes
        v = unescape_tsv(cols.get(1) or "").bytes
        sub = sub.append((k, v))
        total += 1
        if sub.size >= 5000
          b = try Bulk.push_sorted_batch(b, sub).map_error(fn(e) e.to_text end)
          sub = []
        end
      end
    end
  end
  if not sub.empty?
    b = try Bulk.push_sorted_batch(b, sub).map_error(fn(e) e.to_text end)
  end
  Ok((b, total))
end

fn parse_fts_part(files: Files, fpart: Text) : Result(List(Fts.DocumentInput), Text)
  raw = try files.read_text(fpart).map_error(fn(e) e.to_text end)
  var docs = []
  for line in raw.lines.drop(1)
    if not line.trim.empty?
      cols = line.split("\t")
      if cols.size >= 4
        doc_id = unescape_tsv(cols.get(0) or "")
        scope = unescape_tsv(cols.get(1) or "")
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
  Ok(docs)
end

fn stream_fts_part(
  files: Files,
  st_in: Fts.FtsBulkStream,
  fpart: Text
) : Result((Fts.FtsBulkStream, Int), Text)
  docs = try parse_fts_part(files, fpart)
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

fn assert_get_present(db: Modb.Store, bucket: Text, key: Text) : Result(Unit, Text)
  val = try Modb.get(db, bucket, key.bytes).map_error(fn(e) e.to_text end)
  case val
    Some(_): Ok(Unit)
    None: Error("missing expected key '#{key}' in bucket '#{bucket}'")
  end
end

fn assert_valid_json(db: Modb.Store, bucket: Text, key: Text) : Result(Unit, Text)
  val = try Modb.get(db, bucket, key.bytes).map_error(fn(e) e.to_text end)
  bs = try val.or_fail("missing expected JSON key '#{key}' in bucket '#{bucket}'")
  raw = try bs.decode_utf8.or_fail("non-UTF8 value at '#{key}' in bucket '#{bucket}'")
  _ = try Json.parse(raw).map_error(fn(e) "invalid JSON at '#{bucket}/#{key}': #{e}" end)
  Ok(Unit)
end

fn assert_prefix_nonempty(db: Modb.Store, bucket: Text, prefix: Text) : Result(Int, Text)
  p = prefix.bytes
  rows = try Modb.scan(db, bucket, Some(p), None, 25).map_error(fn(e) e.to_text end)
  var matched = 0
  for (k, _v) in rows
    ks = k.decode_utf8 or ""
    if ks.starts_with?(prefix)
      matched += 1
    end
  end
  if matched == 0
    return Error("empty prefix scan '#{prefix}' in bucket '#{bucket}'")
  end
  Ok(matched)
end

fn build_and_verify(console: Console, files: Files, clock: Clock) : Result(Json, Text)
  t0 = clock.now
  m_bytes = try files.read_bytes(".cache/pipeline/pack/pack-manifest.json").map_error(fn(e)
    e.to_text
  end)
  m = try Json.decode[PackManifest](m_bytes).map_error(fn(e) "#{e}" end)

  out_path = "dist/corpus.modb"
  tmp_path = "dist/corpus.modb.tmp"
  try remove_if_exists(files, tmp_path)

  console.print(
    "=== Packing Unified Pure-MoDB corpus.modb (#{m.buckets.size} KV buckets + #{m.fts_doc_count} FTS docs) ==="
  )

  var b = try Bulk.open(files, tmp_path, Bulk.default_options()).map_error(fn(e) e.to_text end)
  var bucket_json = []
  var total_kv_rows = 0

  for bspec in m.buckets
    tb = clock.now
    b = try Bulk.begin_bucket(b, bspec.name).map_error(fn(e) e.to_text end)
    var b_rows = 0
    for part in bspec.parts
      (next_b, added) = try stream_kv_part(files, b, part)
      b = next_b
      b_rows += added
    end
    b = try Bulk.finish_bucket(b).map_error(fn(e) e.to_text end)
    b_ms = elapsed_ms(clock, tb)
    total_kv_rows += b_rows
    console.print("  bucket #{bspec.name}: rows=#{b_rows} (#{b_ms} ms)")
    bucket_json = bucket_json.append(
      Json.Object({
        "name": Json.String(bspec.name),
        "rows": Json.int(b_rows),
        "ms": Json.int(b_ms)
      })
    )
  end

  t_fts = clock.now
  f_idx = Fts.index("corpus")
  var st = try Fts.begin_bulk_stream(files, b, f_idx, ".cache/pipeline/pack/fts_spill").map_error(fn(e)
    Fts.to_text(e)
  end)
  var fts_pushed = 0
  var fpart_i = 0
  for fpart in m.fts_parts
    fpart_i += 1
    (next_st, n_added) = try stream_fts_part(files, st, fpart)
    st = next_st
    fts_pushed += n_added
    if fpart_i % 8 == 0 or fpart_i == m.fts_parts.size
      console.print(
        "  FTS part #{fpart_i}/#{m.fts_parts.size}: #{fts_pushed} docs (#{elapsed_ms(clock, t_fts)} ms)"
      )
    end
  end

  (b_after_fts, fst) = try Fts.finish_bulk_stream(st).map_error(fn(e) Fts.to_text(e) end)
  committed = try Bulk.finish(b_after_fts, 1).map_error(fn(e) e.to_text end)
  fts_ms = elapsed_ms(clock, t_fts)
  build_ms = elapsed_ms(clock, t0)

  ## Atomic temp -> final rename via Files.rename (or remove + rename)
  try remove_if_exists(files, out_path)
  _ = try files.rename(tmp_path, out_path).map_error(fn(e) e.to_text end)
  sz_bytes = try file_size_bytes(files, out_path)

  ## Strict cryptographic integrity audit (`Modb.verify` = 0 leaks)
  t_ver = clock.now
  db_strict = try Modb.open_read_only(files.read_only, out_path).map_error(fn(e) e.to_text end)
  vr = try Modb.verify(db_strict).map_error(fn(e) e.to_text end)
  verify_ms = elapsed_ms(clock, t_ver)
  if vr.live_pages + vr.freelist_chain_pages + vr.free_entries != vr.page_count
    return Error("Modb.verify leak detected in dist/corpus.modb")
  end
  console.print(
    "Modb.verify passed in #{verify_ms} ms: live=#{vr.live_pages}, pages=#{vr.page_count}, size=#{sz_bytes} bytes, leaks=0"
  )

  ## Open preverified store and validate all 17 buckets + FTS df parity + Meta Export digest
  db = try Modb.open_read_only_preverified(files.read_only, out_path).map_error(fn(e)
    e.to_text
  end)

  point_checks = [
    ("meta", "catalog"),
    ("meta", "versification:kjv"),
    ("meta", "books"),
    ("meta", "sync_meta"),
    ("verses", "bsb|Rom|008|028"),
    ("verses", "kjv|Gen|001|001"),
    ("commentary", "calvin-commentaries|Rom|008|028|00368"),
    ("commentary_idx", "calvin-commentaries|Rom|008"),
    ("commentary_by_chapter", "Heb|011"),
    ("xrefs", "Rom|008|028"),
    ("xref_stats", "Isa|041|010"),
    ("words", "Rom|008|028"),
    ("words", "Gen|001|001"),
    ("lexicon", "G0026"),
    ("lexicon_classic", "G26"),
    ("lexicon_classic", "G0026"),
    ("concordance_summary", "s:G0026"),
    ("concordance_summary", "l:αγαπη"),
    ("confessions", "outline|wcf"),
    ("confessions", "article|wcf|3.6"),
    ("confession_by_verse", "Rom|008|028"),
    ("verse_meta", "Rom|008|028"),
    ("doctrinal_tags", "ch|Rom|008")
  ]
  for (bkt, key) in point_checks
    if bkt == "commentary"
      _ = try assert_prefix_nonempty(db, "commentary", "calvin-commentaries|Rom|008|")
    else
      try assert_get_present(db, bkt, key)
    end
  end

  _ = try assert_prefix_nonempty(db, "concordance_strongs", "G0026|")
  _ = try assert_prefix_nonempty(db, "concordance_lemma", "αγαπη|")
  _ = try assert_prefix_nonempty(db, "doctrinal_tags", "locus|salvation_ordo_salutis|")

  json_checks = [
    ("lexicon", "G0026"),
    ("lexicon", "H2617A"),
    ("commentary", "calvin-commentaries|Rom|008|028|00203"),
    ("confessions", "outline|hc"),
    ("confessions", "article|hc|Q1"),
    ("meta", "catalog"),
    ("meta", "sync_meta")
  ]
  for (jbkt, jkey) in json_checks
    try assert_valid_json(db, jbkt, jkey)
  end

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
    if got_df != expected_df
      return Error("FTS df mismatch for '#{term}': got #{got_df}, expected #{expected_df}")
    end
    console.print("  FTS df('#{term}') = #{got_df} (exact parity)")
    df_json = df_json.append(
      Json.Object({"term": Json.String(term), "df": Json.int(got_df)})
    )
  end

  opts10 = Fts.default_search_options(10)
  var query_json = []
  for qtext in ["faith", "justified faith", "\"in Christ Jesus\"", "ἀγάπη", "יְהוָה"]
    tq = clock.now
    hits = try Fts.search_v2(db, f_idx, qtext, opts10, Fts.MatchAnd).map_error(fn(e)
      Fts.to_text(e)
    end)
    qms = elapsed_ms(clock, tq)
    if hits.empty?
      return Error("FTS search returned 0 hits for '#{qtext}'")
    end
    query_json = query_json.append(
      Json.Object({
        "query": Json.String(qtext),
        "hits": Json.int(hits.size),
        "ms": Json.int(qms)
      })
    )
  end

  (meta_snap, _skipped) = try Export.export_filtered_store(
    db,
    false,
    fn(bname) bname == "meta" end,
    clock.now
  ).map_error(fn(e) Export.to_text(e) end)

  Ok(
    Json.Object({
      "ok": Json.Boolean(true),
      "release": Json.String(m.release),
      "archive_sha256": Json.String(m.archive_sha256),
      "corpus_path": Json.String(out_path),
      "corpus_bytes": Json.int(sz_bytes),
      "total_pages": Json.int(committed.total_pages),
      "live_pages": Json.int(vr.live_pages),
      "leaks": Json.int(0),
      "kv_total_rows": Json.int(total_kv_rows),
      "buckets": Json.Array(bucket_json),
      "fts_doc_count": Json.int(fst.doc_count),
      "fts_total_tokens": Json.int(fst.total_tokens),
      "build_ms": Json.int(build_ms),
      "fts_ms": Json.int(fts_ms),
      "verify_ms": Json.int(verify_ms),
      "meta_snapshot_entries": Json.int(meta_snap.entry_count),
      "meta_snapshot_sha256": Json.String(meta_snap.sha256),
      "df_checks": Json.Array(df_json),
      "sample_queries": Json.Array(query_json)
    })
  )
end

fn main(console: Console, files: Files, clock: Clock) : Int
  res = case build_and_verify(console, files, clock)
    Ok(j): j
    Error(msg):
      console.error("pack-corpus failed: #{msg}")
      return 1
  end
  case files.write_text("dist/corpus.manifest.json", "#{Json.encode(res)}\n")
    Ok(Unit):
      console.print("Wrote dist/corpus.manifest.json cleanly.")
      0
    Error(e):
      console.error("failed writing manifest: #{e.to_text}")
      1
  end
end

test "unescape_tsv accurately inverts clean_tsv on JSON escapes and literal newlines"
  assert unescape_tsv("plain text") == "plain text"
  assert unescape_tsv("a\\\\nb") == "a\\nb"
  assert unescape_tsv("a\\nb") == "a\nb"
  assert unescape_tsv("a\\\\\\nb") == "a\\\nb"
  assert unescape_tsv("a\\\\\\\\nb") == "a\\\\nb"
  assert unescape_tsv("a\\\\\"b") == "a\\\"b"
  assert unescape_tsv("\\\\") == "\\"
end
