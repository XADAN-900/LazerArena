#!/bin/sh
# Oyun kaynağını (web_src/game.js) tek dosyaya paketler: npm i three esbuild
npx esbuild web_src/game.js --bundle --format=iife --target=chrome78 --minify --outfile=assets/ar/game.js
