// One purge (purge() in app.ts), for a scheduler: on Cloud Run the job "purge" runs this daily (HOSTING.md).
import { purge } from "./app.ts";
import { httpDocumenso } from "./documenso.ts";

const { DOCUMENSO_URL, DOCUMENSO_API_TOKEN, DOCUMENSO_PUBLIC_URL } = process.env;
if (!DOCUMENSO_URL || !DOCUMENSO_API_TOKEN) throw new Error("Set DOCUMENSO_URL and DOCUMENSO_API_TOKEN");
const doc = httpDocumenso(DOCUMENSO_URL, DOCUMENSO_API_TOKEN, DOCUMENSO_PUBLIC_URL);
console.log(`purged ${await purge(doc, Date.now)} old envelopes`);
