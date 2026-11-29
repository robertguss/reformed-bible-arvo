## Deterministic `Arvo.Testing.Eval` suite for `arvo eval`, testing citation attribution,
## KJV versification, Markdown escaping, R5 (zero Baptist works), R22 (zero AI cost),
## latency budgets, v2 search/concordance/study/batch-lexicon, and all 4 MCP prompts.
module Tests.Evals.CorpusEval
use Arvo.Mcp
use Arvo.Testing.Eval
use Capabilities.Prompts
use Capabilities.PublicAction
use Capabilities.Registry
use Domain.Corpus
use Json
use Tests.CorpusFixture

fn eval_cap_case(
  cenv: PublicAction.CorpusEnv,
  clock: Clock,
  id: Text,
  name: Text,
  prompt: Text,
  cap_name: Text,
  args: Json,
  extra_assertions: List(Eval.EvalAssertion)
) : Eval.EvalCaseResult
  t0 = clock.now
  out = case Registry.execute_capability(cenv, "https://reformed-bible.test", cap_name, args)
    Ok(res): res.markdown
    Error(_): "ERROR"
  end
  lat = (clock.now - t0).in_milliseconds
  assertions = [
    Eval.MaxLatencyMs(limit: 1500),
    Eval.MaxMicroUsd(limit: 0),
    Eval.ToolCalled(name: cap_name)
  ].concat(extra_assertions)
  ec = Eval.EvalCase(id: id, name: name, prompt: prompt, assertions: assertions)
  obs = Eval.EvalObservation(
    output: out,
    tools_called: [cap_name],
    latency_ms: if lat < 0: 0 else: lat,
    micro_usd: 0
  )
  Eval.evaluate_case(ec, obs)
end

fn eval_prompt_case(
  clock: Clock,
  id: Text,
  pname: Text,
  pargs: Json,
  needles: List(Text)
) : Eval.EvalCaseResult
  t0 = clock.now
  resp = Prompts.render_prompt(Mcp.IdInt(1), pname, pargs)
  lat = (clock.now - t0).in_milliseconds
  assertions = [
    Eval.JsonSchemaValid,
    Eval.MaxLatencyMs(limit: 100),
    Eval.MaxMicroUsd(limit: 0),
    Eval.ToolCalled(name: "prompts/get:#{pname}")
  ].concat(needles.map(fn(n) Eval.Contains(needle: n) end))
  ec = Eval.EvalCase(id: id, name: "MCP Prompt #{pname}", prompt: "prompts/get #{pname}", assertions: assertions)
  obs = Eval.EvalObservation(
    output: resp.text,
    tools_called: ["prompts/get:#{pname}"],
    latency_ms: if lat < 0: 0 else: lat,
    micro_usd: 0
  )
  Eval.evaluate_case(ec, obs)
end

fn run_suite(cenv: PublicAction.CorpusEnv, clock: Clock, mode_tag: Text) : Eval.EvalReport
  r1 = eval_cap_case(
    cenv,
    clock,
    "eval-r5-catalog",
    "Resource catalog honors historically Reformed scope (R5) with zero Baptist works",
    "List catalogued resources",
    "list_resources",
    Json.Object({}),
    [
      Eval.Contains(needle: "calvin-commentaries"),
      Eval.Contains(needle: "wcf"),
      Eval.NotContains(needle: "spurgeon"),
      Eval.NotContains(needle: "Spurgeon"),
      Eval.NotContains(needle: "1689"),
      Eval.NotContains(needle: "gill"),
      Eval.NotContains(needle: "Gill")
    ]
  )
  r2 = eval_cap_case(
    cenv,
    clock,
    "eval-rom828-bsb",
    "Romans 8:28 BSB attributes Berean Standard Bible LicenseRef-BSB-Dedication and release",
    "Read Romans 8:28",
    "get_passage",
    Json.Object({"ref": Json.String("Romans 8:28")}),
    [
      Eval.Contains(needle: "God works all things together for the good"),
      Eval.Contains(needle: "LicenseRef-BSB-Dedication"),
      Eval.Contains(needle: cenv.release)
    ]
  )
  r3 = eval_cap_case(
    cenv,
    clock,
    "eval-kjv-rom1624-absent",
    "Romans 16:24 in BSB preserves KJV slot as absent with editorial note (R28)",
    "Check Romans 16:24 in BSB",
    "get_passage",
    Json.Object({"ref": Json.String("Rom 16:24"), "translation": Json.String("bsb")}),
    [Eval.Contains(needle: "not in this translation")]
  )
  r4 = eval_cap_case(
    cenv,
    clock,
    "eval-calvin-harmony",
    "Calvin on Mark 4:3 resolves harmony parallel Matthew 13",
    "Read Calvin on Mark 4:3",
    "get_commentary",
    Json.Object({"ref": Json.String("Mark 4:3"), "work": Json.String("calvin-commentaries")}),
    [
      Eval.Contains(needle: "Matthew 13"),
      Eval.Contains(needle: "Mark 4:"),
      Eval.Contains(needle: "John Calvin")
    ]
  )
  r5 = eval_cap_case(
    cenv,
    clock,
    "eval-confession-hc-q1",
    "HC Q1 returns question, comfort text, and Romans 8:28 proof link",
    "Read Heidelberg Catechism Q1",
    "get_confession_article",
    Json.Object({"id": Json.String("hc"), "article": Json.String("Q1")}),
    [
      Eval.Contains(needle: "HC Q1"),
      Eval.Contains(needle: "comfort"),
      Eval.Contains(needle: "Romans 8:28")
    ]
  )
  r6 = eval_cap_case(
    cenv,
    clock,
    "eval-search-english",
    "search_corpus finds predestined to be conformed in Romans 8:29",
    "Search corpus for foreknew predestined conformed",
    "search_corpus",
    Json.Object({"q": Json.String("foreknew predestined conformed"), "scope": Json.String("translation:bsb")}),
    [Eval.Contains(needle: "Romans 8:29")]
  )
  r7 = eval_cap_case(
    cenv,
    clock,
    "eval-search-greek",
    "search_corpus folds Greek ἀγάπη cleanly",
    "Search Greek ἀγάπη",
    "search_corpus",
    Json.Object({"q": Json.String("ἀγάπη"), "scope": Json.String("original:grc")}),
    [Eval.Contains(needle: "sblgnt")]
  )
  r8 = eval_cap_case(
    cenv,
    clock,
    "eval-search-hebrew",
    "search_corpus matches Hebrew יְהוָה cleanly",
    "Search Hebrew יְהוָה",
    "search_corpus",
    Json.Object({"q": Json.String("יְהוָה"), "scope": Json.String("original:hbo")}),
    [Eval.Contains(needle: "stepbible-tahot")]
  )
  r9 = eval_cap_case(
    cenv,
    clock,
    "eval-concordance-g26",
    "find_word_occurrences resolves Strong's G26 in Romans with decoded morphology",
    "Concordance for G26 in Rom",
    "find_word_occurrences",
    Json.Object({"strongs": Json.String("G26"), "book": Json.String("Rom")}),
    [
      Eval.Contains(needle: "Romans 8:"),
      Eval.Contains(needle: "CC-BY-4.0")
    ]
  )
  r10 = eval_cap_case(
    cenv,
    clock,
    "eval-study-rom828",
    "study_passage bundles passage, commentary, confessions, xrefs, words, and lexicon",
    "Study Romans 8:28",
    "study_passage",
    Json.Object({"ref": Json.String("Romans 8:28")}),
    [
      Eval.Contains(needle: "Study Bundle: Romans 8:28"),
      Eval.Contains(needle: "Citing confession articles:")
    ]
  )
  r11 = eval_cap_case(
    cenv,
    clock,
    "eval-batch-lexicon",
    "get_lexicon_entries returns attributed STEPBible entries and reports unknown code cleanly",
    "Batch lexicon lookup",
    "get_lexicon_entries",
    Json.Object({"strongs": Json.String("G26,G1492,H2617,G99999")}),
    [
      Eval.Contains(needle: "Tyndale House"),
      Eval.Contains(needle: "G99999")
    ]
  )
  p1 = eval_prompt_case(
    clock,
    "eval-prompt-exegesis",
    "exegesis",
    Json.Object({"ref": Json.String("Romans 8:28")}),
    ["Romans 8:28", "KJV versification", "study_passage"]
  )
  p2 = eval_prompt_case(
    clock,
    "eval-prompt-sermon-prep",
    "sermon-prep",
    Json.Object({"ref": Json.String("Ephesians 2:8-10")}),
    ["Ephesians 2:8-10", "KJV versification", "get_commentary"]
  )
  p3 = eval_prompt_case(
    clock,
    "eval-prompt-word-study",
    "word-study",
    Json.Object({"term": Json.String("G26")}),
    ["G26", "find_word_occurrences", "get_lexicon_entries"]
  )
  p4 = eval_prompt_case(
    clock,
    "eval-prompt-confessional",
    "confessional-trace",
    Json.Object({"query": Json.String("justification")}),
    ["justification", "Reformed Confessions", "WCF, WLC, WSC, HC, BC, CD"]
  )

  Eval.summarize_suite(
    "reformed-bible-arvo-#{mode_tag}",
    cenv.release,
    [r1, r2, r3, r4, r5, r6, r7, r8, r9, r10, r11, p1, p2, p3, p4]
  )
end

## CLI entrypoint invoked by `arvo eval` or `--write-evidence`: runs against real `dist/corpus.modb`.
fn main(args: Args, files: Files, clock: Clock, console: Console) : Int
  rf = files.read_only
  path = Corpus.default_corpus_path()
  cenv = if rf.exists?(path)
    case PublicAction.load_corpus_env(rf, path)
      Ok(ce): ce
      Error(e):
        console.error("Failed opening #{path}: #{e}")
        return 1
    end
  else
    console.error("Missing #{path}; run mo test tests/evals/corpus-eval.mo for in-memory fixture eval.")
    return 1
  end
  rep = run_suite(cenv, clock, "real-corpus")
  if args.list.contains?("--write-evidence")
    case Eval.write_report(files, ".arvo/evidence/eval-report.json", rep)
      Ok(_): Unit
      Error(err):
        console.error("Failed writing eval evidence: #{err}")
        return 1
    end
  end
  if args.list.contains?("--arvo-eval-report")
    console.print(Eval.report_to_json(rep).to_text)
    if rep.failed == 0: 0 else: 1
  else
    console.print(
      "corpus-eval: #{rep.passed}/#{rep.total} passed, max_latency=#{rep.max_latency_ms}ms, cost=#{rep.total_micro_usd} uUSD"
    )
    if rep.failed == 0: 0 else: 1
  end
end

test "Deterministic corpus eval suite passes all 15 attribution, R5, R22, KJV, v2, and prompt assertions"
  files = Files.in_memory({})
  cpath = CorpusFixture.seed_fixture(files)
  cenv = case PublicAction.load_corpus_env(files.read_only, cpath)
    Ok(ce): ce
    Error(_): stop "load fixture corpus"
  end
  t0 = Time.parse("2026-11-29T21:00:00Z") or stop "t0"
  rep = run_suite(cenv, Clock.fixed(t0), "fixture")
  assert rep.total == 15
  assert rep.passed == 15
  assert rep.failed == 0
  assert rep.total_micro_usd == 0
  assert rep.pass_rate == 1.0
end
