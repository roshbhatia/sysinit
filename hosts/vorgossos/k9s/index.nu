def main [page: path, fonts: path, output: path] {
    let css = open $fonts | each {|face|
        let data = open --raw $face.path | encode base64
        $"@font-face{font-family:'Ioskeley Mono';font-weight:($face.weight);font-style:($face.style);font-display:block;src:url\(data:font/woff2;base64,($data)\) format\('woff2'\);}"
    } | str join
    let refit = "<script>document.fonts.ready.then(function(){window.dispatchEvent(new Event('resize'));});</script>"
    let html = open --raw $page
    if not ($html | str contains '</head>') { error make {msg: 'Missing ttyd index head'} }
    $html | str replace '</head>' $"<style>($css)</style>($refit)</head>" | save $output
}
