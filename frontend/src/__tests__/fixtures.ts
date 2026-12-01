const pages = import.meta.glob("../../../.arvo/fixtures/**/*.json", {
  eager: true,
  import: "default",
}) as Record<string, { component: string; props: unknown }>;

export function fixture<T>(name: string): T {
  const page = pages[`../../../.arvo/fixtures/${name}.json`];
  if (!page) throw new Error(`missing fixture ${name}; run: mo run main.mo --arvo-export-fixtures`);
  return page.props as T;
}
