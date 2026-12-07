{ lib, stdenv, swift, cmark-gfm }:

stdenv.mkDerivation {
  pname = "mdview";
  version = "0.1.0";
  src = lib.cleanSource ../.;

  nativeBuildInputs = [ swift ];
  buildInputs = [ cmark-gfm ];

  dontConfigure = true;

  buildPhase = ''
    runHook preBuild

    # Reuse the same C interfaces as the SwiftPM build without fetching packages at build time.
    core=$(find "${lib.getDev cmark-gfm}/include" -name cmark-gfm.h -print -quit)
    extensions=$(find "${lib.getDev cmark-gfm}/include" -name cmark-gfm-core-extensions.h -print -quit)
    test -n "$core" && test -n "$extensions"
    cat > cmark.modulemap <<MAP
    module cmark_gfm { header "$core" export * }
    module cmark_gfm_extensions { header "$extensions" export * }
    MAP

    swiftc -O -whole-module-optimization -swift-version 5 -module-name mdview \
      -target ${if stdenv.hostPlatform.isAarch64 then "arm64" else "x86_64"}-apple-macosx14.0 \
      -Xcc "-fmodule-map-file=$PWD/cmark.modulemap" \
      -L "${lib.getLib cmark-gfm}/lib" -lcmark-gfm -lcmark-gfm-extensions \
      Sources/mdview/*.swift -o mdview

    runHook postBuild
  '';

  doCheck = true;
  checkPhase = ''
    runHook preCheck
    ./mdview --version
    response=$(printf '%s\n' '{"jsonrpc":"2.0","id":1,"method":"tools/list"}' | ./mdview --mcp)
    for tool in list_documents open_document close_document highlight_line list_comment; do
      printf '%s' "$response" | grep -q "\"$tool\""
    done
    runHook postCheck
  '';

  installPhase = ''
    runHook preInstall
    bundle="$out/Applications/mdview.app"
    install -Dm755 mdview "$bundle/Contents/MacOS/mdview"
    install -Dm644 packaging/Info.plist "$bundle/Contents/Info.plist"
    substituteInPlace "$bundle/Contents/Info.plist" \
      --replace-fail "LSMinimumSystemVersion</key><string>13.0" "LSMinimumSystemVersion</key><string>14.0"
    mkdir -p "$out/bin"
    ln -s ../Applications/mdview.app/Contents/MacOS/mdview "$out/bin/mdview"
    runHook postInstall
  '';

  meta = {
    description = "Native macOS Markdown viewer with local MCP tools";
    homepage = "https://github.com/gen740/mdview";
    mainProgram = "mdview";
    platforms = lib.platforms.darwin;
  };
}
