{
  colors,
  appearance,
  font,
  defaultSearchUrl,
  searchEngines,
  wallpaper,
}:
let
  engines = builtins.toJSON (
    builtins.listToAttrs (
      map (engine: {
        name = engine.shortcut;
        value = engine.url;
      }) searchEngines
    )
  );
  # Multiplying by base00 maps the wallpaper's light areas to base00, so the page meets the toolbar without a seam.
  background =
    if wallpaper == null then
      "#${colors.base00}"
    else
      "url(\"new-tab-wallpaper\") center / cover no-repeat fixed, #${colors.base00}";
in
{
  # Extension pages forbid inline scripts.
  "new-tab.js" = ''
    const engines = ${engines};
    const defaultSearchUrl = ${builtins.toJSON defaultSearchUrl};
    const clock = document.getElementById("clock");
    const tick = () => {
      clock.textContent = new Date().toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" });
    };
    tick();
    setInterval(tick, 1000);
    document.getElementById("search").addEventListener("submit", (event) => {
      event.preventDefault();
      const query = event.target.q.value.trim();
      if (!query) return;
      const [shortcut, ...rest] = query.split(/\s+/);
      const url = engines[shortcut] && rest.length ? engines[shortcut] : defaultSearchUrl;
      const terms = url === defaultSearchUrl ? query : rest.join(" ");
      location.href = url.replace("{searchTerms}", encodeURIComponent(terms));
    });
  '';

  "new-tab.html" = ''
    <!doctype html>
    <html lang="en">
      <head>
        <meta charset="utf-8">
        <title>New Tab</title>
        <style>
          html {
            color-scheme: ${appearance};
            background: ${background};
            background-blend-mode: multiply;
            color: #${colors.base05};
            font-family: ${builtins.toJSON font}, monospace;
          }
          body {
            min-height: 100vh;
            margin: 0;
            display: grid;
            place-content: center;
            justify-items: center;
            gap: 1.5rem;
          }
          time {
            font-size: 4rem;
            color: #${colors.base06};
          }
          input {
            width: min(36rem, 80vw);
            padding: 0.75rem 1rem;
            border: 1px solid #${colors.base02};
            border-radius: 0.5rem;
            background: #${colors.base01}e6;
            color: #${colors.base05};
            font: inherit;
            outline: none;
          }
          input:focus {
            border-color: #${colors.base0D};
          }
          input::placeholder {
            color: #${colors.base03};
          }
        </style>
      </head>
      <body>
        <time id="clock"></time>
        <form id="search">
          <input name="q" autocomplete="off" placeholder="search, or np/no/hm/gh query" autofocus>
        </form>
        <script src="new-tab.js"></script>
      </body>
    </html>
  '';

  "manifest.json" = builtins.toJSON {
    manifest_version = 3;
    name = "sysinit new tab";
    version = "1.0";
    chrome_url_overrides.newtab = "new-tab.html";
  };
}
