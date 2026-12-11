import { readFile, writeFile } from "node:fs/promises";
const config = JSON.parse(await readFile(process.argv[2] ?? "config/auth.local.json", "utf8"));
try {
  const downloaded = JSON.parse(await readFile("config/google-desktop-client.json", "utf8"));
  if (!downloaded.installed?.client_id) throw new Error("Expected the JSON for a Desktop app OAuth client.");
  config.desktopClientId = downloaded.installed.client_id;
  config.desktopClientSecret = downloaded.installed.client_secret ?? "";
} catch (error) { if (error.code !== "ENOENT") throw error; }
if (config.enabled && (!config.firebase?.apiKey || !config.firebase?.appId
    || config.firebase.projectId !== "swadarshan-chakra"
    || config.firebase.authDomain !== "swadarshan-chakra.web.app"
    || !config.desktopClientId?.endsWith(".apps.googleusercontent.com"))) throw new Error("Complete the public Firebase and desktop OAuth configuration first.");
// Only public identifiers are committed. The desktop client value is injected into the packaged
// bundle from the ignored download or a CI secret, never into the source configuration.
const { desktopClientSecret: privateBuildValue, ...native } = config;
await writeFile("Sources/SwadarshanChakra/Resources/Auth.json", JSON.stringify(native, null, 2) + "\n");
const { desktopClientId, desktopClientSecret, functionsRegion, ...web } = config;
await writeFile("web/auth-config.json", JSON.stringify(web, null, 2) + "\n");
console.log(`Auth ${config.enabled ? "enabled" : "disabled"}. No credentials printed.`);
