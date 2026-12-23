# vendor

`sodium.bundle.js` : libsodium.js 0.7.15 (paquet npm `libsodium-wrappers`, licence ISC) empaqueté en un seul fichier
avec esbuild. Aucun code n'est chargé depuis Internet : la page n'utilise que ce fichier.

Reconstruction : `npm i libsodium-wrappers@0.7.15 esbuild`, puis un point d'entrée contenant
`import s from "libsodium-wrappers"; window.sodiumReady = s.ready.then(() => (window.sodium = s));`
et `esbuild entry.js --bundle --minify --format=iife --outfile=sodium.bundle.js`.
