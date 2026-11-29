## Phase 1 Crucible Benchmark: Pure MoDB Bulk, Value Compression, Preverified Reads, and FTS v2.
module CrucibleBench
use Json
use Modb
use Modb.Bulk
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

struct ConfessionRow
  confession: Text
  article_id: Text
  label: Text
  body: Text
end

struct WordRow
  resource: Text
  language: Text
  book: Text
  chapter: Int
  verse: Int
  surface: Text
  glosses: Text
end

struct LexiconRow
  strongs: Text
  lemma: Text
  gloss: Text
  definition: Text
end

fn verses_table() : Table.Table(Text, VerseRow)
  Table.text_key[VerseRow]("verses")
end

fn commentary_table() : Table.Table(Text, CommentaryRow)
  Table.text_key[CommentaryRow]("commentary")
end

fn confessions_table() : Table.Table(Text, ConfessionRow)
  Table.text_key[ConfessionRow]("confessions")
end

fn words_table() : Table.Table(Text, WordRow)
  Table.text_key[WordRow]("words")
end

fn lexicon_table() : Table.Table(Text, LexiconRow)
  Table.text_key[LexiconRow]("lexicon")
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

fn load_kv_batches(
  db_in: Modb.Store,
  tbl: Table.Table(Text, V),
  entries: List((Text, V)),
  batch_size: Int
) : Result(Modb.Store, Text)
  var db = db_in
  var offset = 0
  total = entries.size
  while offset < total
    chunk = entries.drop(offset).take(batch_size)
    db = try Table.transact(
      db,
      fn(e) e.to_text end,
      fn(tx)
        tx1 = try Table.put_many(tx, tbl, chunk).map_error(fn(e) e.to_text end)
        Ok((tx1, Unit))
      end
    ).map(fn(p) p.0 end)
    offset += chunk.size
  end
  Ok(db)
end

fn parse_verses(raw: Text) : (List((Text, VerseRow)), List(Text))
  var rows = []
  var keys = []
  for line in raw.lines.drop(1)
    if not line.trim.empty?
      cols = line.split("\t")
      if cols.size >= 6
        k = cols.get(0) or ""
        tr = cols.get(1) or ""
        bk = cols.get(2) or ""
        ch = (cols.get(3) or "0").to_int or 0
        vs = (cols.get(4) or "0").to_int or 0
        tx = unescape_tsv(cols.get(5) or "")
        rows = rows.append((
          k,
          VerseRow(translation: tr, book: bk, chapter: ch, verse: vs, text: tx)
        ))
        keys = keys.append(k)
      end
    end
  end
  (rows, keys)
end

fn parse_commentary(raw: Text) : (List((Text, CommentaryRow)), List(Text))
  var rows = []
  var large_keys = []
  for line in raw.lines.drop(1)
    if not line.trim.empty?
      cols = line.split("\t")
      if cols.size >= 6
        k = cols.get(0) or ""
        wk = cols.get(1) or ""
        bk = cols.get(2) or ""
        rf = cols.get(3) or ""
        bs = (cols.get(4) or "0").to_int or 0
        bd = unescape_tsv(cols.get(5) or "")
        rows = rows.append((k, CommentaryRow(work: wk, book: bk, ref: rf, bytes: bs, body: bd)))
        if bs > 5120
          large_keys = large_keys.append(k)
        end
      end
    end
  end
  (rows, large_keys)
end

fn parse_confessions(raw: Text) : List((Text, ConfessionRow))
  var rows = []
  for line in raw.lines.drop(1)
    if not line.trim.empty?
      cols = line.split("\t")
      if cols.size >= 5
        k = cols.get(0) or ""
        cf = cols.get(1) or ""
        aid = cols.get(2) or ""
        lbl = unescape_tsv(cols.get(3) or "")
        bd = unescape_tsv(cols.get(4) or "")
        rows = rows.append((k, ConfessionRow(confession: cf, article_id: aid, label: lbl, body: bd)))
      end
    end
  end
  rows
end

fn parse_words(raw: Text) : List((Text, WordRow))
  var rows = []
  for line in raw.lines.drop(1)
    if not line.trim.empty?
      cols = line.split("\t")
      if cols.size >= 8
        k = cols.get(0) or ""
        res = cols.get(1) or ""
        lang = cols.get(2) or ""
        bk = cols.get(3) or ""
        ch = (cols.get(4) or "0").to_int or 0
        vs = (cols.get(5) or "0").to_int or 0
        surf = unescape_tsv(cols.get(6) or "")
        gl = unescape_tsv(cols.get(7) or "")
        rows = rows.append((
          k,
          WordRow(
            resource: res,
            language: lang,
            book: bk,
            chapter: ch,
            verse: vs,
            surface: surf,
            glosses: gl
          )
        ))
      end
    end
  end
  rows
end

fn parse_lexicon(raw: Text) : List((Text, LexiconRow))
  var rows = []
  for line in raw.lines.drop(1)
    if not line.trim.empty?
      cols = line.split("\t")
      if cols.size >= 5
        k = cols.get(0) or ""
        st = cols.get(1) or ""
        lm = unescape_tsv(cols.get(2) or "")
        gl = unescape_tsv(cols.get(3) or "")
        df = unescape_tsv(cols.get(4) or "")
        rows = rows.append((k, LexiconRow(strongs: st, lemma: lm, gloss: gl, definition: df)))
      end
    end
  end
  rows
end

fn parse_fts_docs(raw: Text, limit_n: Int) : List(Fts.DocumentInput)
  var docs = []
  for line in raw.lines.drop(1)
    break if docs.size >= limit_n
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

fn encode_table_rows(
  tbl: Table.Table(Text, V),
  entries: List((Text, V))
) : List((Bytes, Bytes))
  var out = []
  enc_key = tbl.key_codec.encode
  enc_val = tbl.encode_value
  for (k, v) in entries
    out = out.append((enc_key(k), enc_val(v)))
  end
  out
end

fn run_kv_bench(console: Console, files: Files, clock: Clock) : Result(Json, Text)
  kv_path = "bench/crucible-kv.modb"
  try remove_if_exists(files, kv_path)

  console.print("=== Benchmark 1: Pure MoDB Bulk + Value Compression (48,155 rows) ===")
  v_raw = try files.read_text("slice/verses.part1.tsv").map_error(fn(e) e.to_text end)
  (verse_rows, verse_keys) = parse_verses(v_raw)

  var comm_rows_all = []
  var large_comm_keys = []
  for p in [
    "slice/commentary.part1.tsv",
    "slice/commentary.part2.tsv",
    "slice/commentary.part3.tsv",
    "slice/commentary.part4.tsv"
  ]
    craw = try files.read_text(p).map_error(fn(e) e.to_text end)
    (crows, lkeys) = parse_commentary(craw)
    comm_rows_all = comm_rows_all.concat(crows)
    large_comm_keys = large_comm_keys.concat(lkeys)
  end

  cf_raw = try files.read_text("slice/confessions.part1.tsv").map_error(fn(e) e.to_text end)
  conf_rows = parse_confessions(cf_raw)

  w_raw = try files.read_text("slice/words.part1.tsv").map_error(fn(e) e.to_text end)
  word_rows = parse_words(w_raw)

  l_raw = try files.read_text("slice/lexicon.part1.tsv").map_error(fn(e) e.to_text end)
  lex_rows = parse_lexicon(l_raw)

  console.print(
    "Parsed slice: verses=#{verse_rows.size}, commentary=#{comm_rows_all.size} (>5KiB=#{large_comm_keys
      .size}), confessions=#{conf_rows.size}, words=#{word_rows.size}, lexicon=#{lex_rows.size}"
  )

  vtbl = verses_table()
  ctbl = commentary_table()
  cftbl = confessions_table()
  wtbl = words_table()
  ltbl = lexicon_table()

  t_bulk = clock.now
  b0 = try Bulk.open(files, kv_path, Bulk.default_options()).map_error(fn(e) e.to_text end)

  tv = clock.now
  b1 = try Bulk.put_bucket_unsorted(b0, "verses", encode_table_rows(vtbl, verse_rows)).map_error(fn(e)
    e.to_text
  end)
  verses_ms = elapsed_ms(clock, tv)
  console.print("Bulk verses (#{verse_rows.size} rows): #{verses_ms} ms")

  tc = clock.now
  b2 = try Bulk.put_bucket_unsorted(b1, "commentary", encode_table_rows(ctbl, comm_rows_all))
    .map_error(fn(e) e.to_text end)
  comm_ms = elapsed_ms(clock, tc)
  console.print("Bulk commentary (#{comm_rows_all.size} rows): #{comm_ms} ms")

  tcf = clock.now
  b3 = try Bulk.put_bucket_unsorted(b2, "confessions", encode_table_rows(cftbl, conf_rows))
    .map_error(fn(e) e.to_text end)
  conf_ms = elapsed_ms(clock, tcf)
  console.print("Bulk confessions (#{conf_rows.size} rows): #{conf_ms} ms")

  tw = clock.now
  b4 = try Bulk.put_bucket_unsorted(b3, "words", encode_table_rows(wtbl, word_rows)).map_error(fn(e)
    e.to_text
  end)
  words_ms = elapsed_ms(clock, tw)
  console.print("Bulk words (#{word_rows.size} rows): #{words_ms} ms")

  tl = clock.now
  b5 = try Bulk.put_bucket_unsorted(b4, "lexicon", encode_table_rows(ltbl, lex_rows)).map_error(fn(e)
    e.to_text
  end)
  lex_ms = elapsed_ms(clock, tl)
  console.print("Bulk lexicon (#{lex_rows.size} rows): #{lex_ms} ms")

  committed = try Bulk.finish(b5, 1).map_error(fn(e) e.to_text end)
  total_load_ms = elapsed_ms(clock, t_bulk)

  db5 = try Modb.open_read_only(files.read_only, kv_path).map_error(fn(e) e.to_text end)
  kv_pages = committed.total_pages
  kv_size = try file_size_bytes(files, kv_path)

  tver = clock.now
  rep = try Modb.verify(db5).map_error(fn(e) e.to_text end)
  verify_ms = elapsed_ms(clock, tver)
  if rep.live_pages + rep.freelist_chain_pages + rep.free_entries != rep.page_count
    return Error("KV leak detected by Modb.verify")
  end
  console.print(
    "KV bulk total=#{total_load_ms} ms | size=#{kv_size} B | pages=#{kv_pages} | verify=#{verify_ms} ms (live=#{rep
      .live_pages}, free=#{rep.free_entries})"
  )

  ## Preverified fast read-only open benchmarks (SHA-256 checked on MetaPages; fast framing on leaves)
  fast_db = try Modb.open_read_only_preverified(files.read_only, kv_path).map_error(fn(e)
    e.to_text
  end)

  twv = clock.now
  for i in 0..1000
    k = verse_keys.get((i * 97).floor_mod(verse_keys.size)) or ""
    case try Table.get(fast_db, vtbl, k).map_error(fn(e) e.to_text end)
      Some(_): Unit
      None: return Error("missing warm verse #{k}")
    end
  end
  warm_verse_1000_ms = elapsed_ms(clock, twv)

  twc = clock.now
  for i in 0..200
    k = large_comm_keys.get((i * 37).floor_mod(large_comm_keys.size)) or ""
    case try Table.get(fast_db, ctbl, k).map_error(fn(e) e.to_text end)
      Some(_): Unit
      None: return Error("missing warm large commentary #{k}")
    end
  end
  warm_comm_200_ms = elapsed_ms(clock, twc)

  tws = clock.now
  for _ in 0..100
    hits = try Modb.prefix_scan(fast_db, "verses", "bsb|Rom|008|".bytes, 0).map_error(fn(e)
      e.to_text
    end)
    if hits.size != 39
      return Error("expected 39 verses in Rom 8, got #{hits.size}")
    end
  end
  warm_scan_100_ms = elapsed_ms(clock, tws)

  ## Cold lookups (fresh open_read_only_preverified with empty cache)
  cold_db = try Modb.open_read_only_preverified(files.read_only, kv_path).map_error(fn(e)
    e.to_text
  end)
  tcv = clock.now
  for i in 0..1000
    k = verse_keys.get((i * 97).floor_mod(verse_keys.size)) or ""
    case try Table.get(cold_db, vtbl, k).map_error(fn(e) e.to_text end)
      Some(_): Unit
      None: return Error("missing cold verse #{k}")
    end
  end
  cold_verse_1000_ms = elapsed_ms(clock, tcv)

  cold_db2 = try Modb.open_read_only_preverified(files.read_only, kv_path).map_error(fn(e)
    e.to_text
  end)
  tcc = clock.now
  for i in 0..200
    k = large_comm_keys.get((i * 37).floor_mod(large_comm_keys.size)) or ""
    case try Table.get(cold_db2, ctbl, k).map_error(fn(e) e.to_text end)
      Some(_): Unit
      None: return Error("missing cold commentary #{k}")
    end
  end
  cold_comm_200_ms = elapsed_ms(clock, tcc)

  ## Owen largest single Hebrews section (411 KiB) warm vs cold
  owen_key = "owen-hebrews|Heb|00000|Heb.1.1-Heb.1.2"
  cold_db3 = try Modb.open_read_only_preverified(files.read_only, kv_path).map_error(fn(e)
    e.to_text
  end)
  to_cold = clock.now
  _ = try Table.get(cold_db3, ctbl, owen_key).map_error(fn(e) e.to_text end)
  owen_cold_ms = elapsed_ms(clock, to_cold)
  to_warm = clock.now
  _ = try Table.get(cold_db3, ctbl, owen_key).map_error(fn(e) e.to_text end)
  owen_warm_ms = elapsed_ms(clock, to_warm)

  console.print(
    "KV reads (preverified): warm_1000_verse=#{warm_verse_1000_ms} ms | cold_1000_verse=#{cold_verse_1000_ms} ms | warm_200_large_comm=#{warm_comm_200_ms} ms | cold_200_large_comm=#{cold_comm_200_ms} ms | warm_100_chap_scan=#{warm_scan_100_ms} ms | owen_411k_cold=#{owen_cold_ms} ms / warm=#{owen_warm_ms} ms"
  )

  Ok(
    Json.Object({
      "verses_rows": Json.int(verse_rows.size),
      "commentary_rows": Json.int(comm_rows_all.size),
      "large_commentary_rows": Json.int(large_comm_keys.size),
      "confession_rows": Json.int(conf_rows.size),
      "word_rows": Json.int(word_rows.size),
      "lexicon_rows": Json.int(lex_rows.size),
      "verses_load_ms": Json.int(verses_ms),
      "commentary_load_ms": Json.int(comm_ms),
      "confessions_load_ms": Json.int(conf_ms),
      "words_load_ms": Json.int(words_ms),
      "lexicon_load_ms": Json.int(lex_ms),
      "total_load_ms": Json.int(total_load_ms),
      "file_bytes": Json.int(kv_size),
      "page_count": Json.int(kv_pages),
      "verify_ms": Json.int(verify_ms),
      "warm_verse_1000_ms": Json.int(warm_verse_1000_ms),
      "cold_verse_1000_ms": Json.int(cold_verse_1000_ms),
      "warm_comm_200_ms": Json.int(warm_comm_200_ms),
      "cold_comm_200_ms": Json.int(cold_comm_200_ms),
      "warm_chap_scan_100_ms": Json.int(warm_scan_100_ms),
      "owen_411k_cold_ms": Json.int(owen_cold_ms),
      "owen_411k_warm_ms": Json.int(owen_warm_ms)
    })
  )
end

fn run_fts_bench(console: Console, files: Files, clock: Clock, max_docs: Int) : Result(Json, Text)
  fts_path = "bench/crucible-fts.modb"
  try remove_if_exists(files, fts_path)

  console.print("=== Benchmark 2: Pure MoDB Streaming FTS v2 Indexing (all 17,333 Crucible docs) ===")
  f_idx = Fts.index("corpus")
  b0 = try Bulk.open(files, fts_path, Bulk.default_options()).map_error(fn(e) e.to_text end)
  var st = try Fts.begin_bulk_stream(files, b0, f_idx, "bench/crucible_spill").map_error(fn(e)
    Fts.to_text(e)
  end)

  t_start = clock.now
  var total_loaded = 0
  var checkpoints = []
  var next_cp = 5000

  for part_path in [
    "slice/docs_fts.part1.tsv",
    "slice/docs_fts.part2.tsv",
    "slice/docs_fts.part3.tsv",
    "slice/docs_fts.part4.tsv"
  ]
    remaining = max_docs - total_loaded
    break if remaining <= 0
    f_raw = try files.read_text(part_path).map_error(fn(e) e.to_text end)
    chunk_docs = parse_fts_docs(f_raw, remaining)
    st = try Fts.push_bulk_chunk(st, chunk_docs).map_error(fn(e) Fts.to_text(e) end)
    total_loaded += chunk_docs.size
    cum_ms = elapsed_ms(clock, t_start)
    if total_loaded >= next_cp or part_path == "slice/docs_fts.part4.tsv"
      console.print("FTS streamed docs=#{total_loaded}: elapsed=#{cum_ms} ms")
      checkpoints = checkpoints.append(
        Json.Object({"docs": Json.int(total_loaded), "cumulative_ms": Json.int(cum_ms)})
      )
      next_cp += 5000
    end
  end

  (b1, fst) = try Fts.finish_bulk_stream(st).map_error(fn(e) Fts.to_text(e) end)
  committed = try Bulk.finish(b1, 1).map_error(fn(e) e.to_text end)
  total_fts_ms = elapsed_ms(clock, t_start)
  fts_size = try file_size_bytes(files, fts_path)

  db_strict = try Modb.open_read_only(files.read_only, fts_path).map_error(fn(e) e.to_text end)
  vr = try Modb.verify(db_strict).map_error(fn(e) e.to_text end)
  if vr.live_pages + vr.freelist_chain_pages + vr.free_entries != vr.page_count
    return Error("FTS leak detected by Modb.verify")
  end

  db = try Modb.open_read_only_preverified(files.read_only, fts_path).map_error(fn(e) e.to_text end)
  console.print(
    "FTS v2 stats: docs=#{fst.doc_count}, tokens=#{fst.total_tokens}, size=#{fts_size} B, pages=#{committed
      .total_pages}, build_ms=#{total_fts_ms}"
  )

  queries = [
    ("en_rare_propitiation", "propitiation"),
    ("en_rare_melchizedek", "melchizedek"),
    ("en_med_covenant", "covenant"),
    ("en_med_justification", "justification"),
    ("en_hot_faith", "faith"),
    ("en_hot_lord", "lord"),
    ("en_multi_justified_faith", "justified faith"),
    ("en_phrase_in_christ_jesus", "\"in Christ Jesus\""),
    ("grc_accented_agape", "ἀγάπη"),
    ("grc_unaccented_agape", "αγαπη"),
    ("grc_accented_dikaiosyne", "δικαιοσύνη"),
    ("grc_unaccented_dikaiosyne", "δικαιοσυνη"),
    ("grc_accented_pistis", "πίστις"),
    ("grc_unaccented_pistis", "πιστις"),
    ("hbo_pointed_yhwh", "יְהוָה"),
    ("hbo_unpointed_yhwh", "יהוה"),
    ("hbo_pointed_hesed", "חֶסֶד"),
    ("hbo_unpointed_hesed", "חסד"),
    ("hbo_pointed_berit", "בְּרִית"),
    ("hbo_unpointed_berit", "ברית")
  ]

  opts_top20 = Fts.default_search_options(20)
  opts_count = Fts.default_search_options(50000)
  var q_results = []
  for (qname, qtext) in queries
    mode = if qname == "en_multi_justified_faith": Fts.MatchAnd else: Fts.MatchOr
    t_cnt = clock.now
    all_hits = try Fts.search_v2(db, f_idx, qtext, opts_count, mode).map_error(fn(e) Fts.to_text(e) end)
    count_ms = elapsed_ms(clock, t_cnt)

    t5 = clock.now
    var top_n = 0
    for _ in 0..5
      h20 = try Fts.search_v2(db, f_idx, qtext, opts_top20, mode).map_error(fn(e) Fts.to_text(e) end)
      top_n = h20.size
    end
    top20_5x_ms = elapsed_ms(clock, t5)

    console.print(
      "Query #{qname} (#{qtext}): total_hits=#{all_hits.size} (#{count_ms} ms) | top20_5x=#{top20_5x_ms} ms (returned=#{top_n})"
    )
    q_results = q_results.append(
      Json.Object({
        "name": Json.String(qname),
        "query": Json.String(qtext),
        "total_hits": Json.int(all_hits.size),
        "count_ms": Json.int(count_ms),
        "top20_5x_ms": Json.int(top20_5x_ms),
        "top20_avg_ms": (top20_5x_ms.to_float / 5.0).to_json
      })
    )
  end

  Ok(
    Json.Object({
      "indexed_docs": Json.int(fst.doc_count),
      "stopped_early": Json.Boolean(false),
      "total_index_ms": Json.int(total_fts_ms),
      "file_bytes": Json.int(fts_size),
      "page_count": Json.int(committed.total_pages),
      "total_tokens": Json.int(fst.total_tokens),
      "checkpoints": Json.Array(checkpoints),
      "queries": Json.Array(q_results)
    })
  )
end

fn main(args: Args, console: Console, files: Files, clock: Clock) : Int
  max_docs = case args.list.first
    Some(s):
      n = s.to_int or 100000
      if n > 0: n else: 100000
    None: 100000
  end
  kv_res = case run_kv_bench(console, files, clock)
    Ok(j): j
    Error(msg):
      console.error("KV bench failed: #{msg}")
      return 1
  end
  fts_res = case run_fts_bench(console, files, clock, max_docs)
    Ok(j): j
    Error(msg):
      console.error("FTS bench failed: #{msg}")
      return 1
  end
  report = Json.Object({"kv": kv_res, "fts": fts_res})
  case files.write_text("bench/modb-bench-results.json", "#{Json.encode(report)}\n")
    Ok(Unit): Unit
    Error(e):
      console.error("failed writing json: #{e.to_text}")
      return 1
  end
  console.print("Wrote bench/modb-bench-results.json cleanly.")
  0
end
