export interface TextRun {
  text: string;
  emphasis?: boolean;
}

export interface VerseRow {
  verse: number;
  heading?: string;
  text?: TextRun[];
  absent?: boolean;
  note?: string;
}

export interface Word {
  position: number;
  surface: string;
  transliteration?: string;
  lemma?: string;
  strongs?: string;
  stepStrongs?: string;
  morphology?: string;
  morphologyDecoded?: string;
  gloss?: string;
}

export interface VerseWords {
  resourceId: string;
  language: string;
  verse: number;
  words: Word[];
  notes: string[];
}

export interface LexiconEntry {
  resourceId: string;
  strongs: string;
  stepStrongs: string;
  lemma: string;
  transliteration?: string;
  gloss?: string;
  definition?: string;
  occurrenceCount?: number;
  distinctVerses?: number;
}

export interface Study {
  words: VerseWords[];
  lexicon: LexiconEntry[];
}

export interface Envelope<T> {
  items: { value: T; attribution: { resourceId: string } }[];
  resources: { resourceId: string; coverage: string }[];
  cursor?: string;
}

export interface ResolvedReference {
  display: string;
  url: string;
}

export interface Occurrence {
  ref: string;
  display: string;
  url: string;
  surface: string;
  morphologyDecoded?: string;
  bsbText?: string;
}

export interface Concordance {
  summary: {
    total: number;
    distinctVerses: number;
    distinctBooks: number;
    byBook: [string, number, number][];
  };
  occurrences: Occurrence[];
}
