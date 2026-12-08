import { docs } from "../../.source";
import { loader } from "fumadocs-core/source";

const rawSource = docs.toFumadocsSource() as unknown as {
  files: unknown[] | (() => unknown[]);
};

export const source = loader({
  baseUrl: "/docs",
  source: {
    files: (typeof rawSource.files === "function"
      ? rawSource.files()
      : rawSource.files) as ReturnType<typeof docs.toFumadocsSource>["files"],
  },
});
