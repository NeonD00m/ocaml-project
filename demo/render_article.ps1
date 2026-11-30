$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$markup = (ConvertFrom-Markdown -Path (Join-Path $root 'article.md')).Html
$markup = $markup.Replace('src="docs/images/', 'src="images/')
$source = 'https://github.com/NeonD00m/ocaml-project'
$markup = $markup -replace 'href="((?:ocaml-nanochat|nanochat)/)', ('href="' + $source + '/blob/main/$1')
$markup = [regex]::Replace($markup, '<p>(<img src="(images/[^"\r\n]+)"[^>]*>)</p>\s*<p><em>([^<]+)</em></p>', {
    param($match)
    return '<figure><a href="' + $match.Groups[2].Value + '">' + $match.Groups[1].Value +
        '</a><figcaption>' + $match.Groups[3].Value + '</figcaption></figure>'
})

$page = @"
<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>How OCaml packed training batches faster than Python</title>
  <link rel="stylesheet" href="assets/style.css">
</head>
<body>
  <header class="site-header">
    <div class="shell header-inner">
      <a class="brand" href="index.html">CSEN 171 / model demo</a>
      <nav aria-label="Site">
        <a href="index.html#outputs">Outputs</a>
        <a href="article.html" aria-current="page">Article</a>
        <a href="$source">Source</a>
      </nav>
    </div>
  </header>
  <main class="article">
$($markup.TrimEnd())
  </main>
</body>
</html>
"@

Set-Content -LiteralPath (Join-Path $root 'docs/article.html') -Value $page -Encoding utf8
