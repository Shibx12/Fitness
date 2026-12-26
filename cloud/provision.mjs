// Run locally. stdout contains only the verifier for Wrangler, never the key.
import {readFileSync} from "node:fs";
import {createHash} from "node:crypto";
import {credentials} from "../docs/sync.mjs";
const {token}=await credentials(readFileSync(process.argv[2],"utf8").trim());
console.log(JSON.stringify({SYNC_VERIFIER:createHash("sha256").update(token).digest("hex")}));
