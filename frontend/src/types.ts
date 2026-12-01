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
