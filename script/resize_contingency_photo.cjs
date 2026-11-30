const { readFileSync } = require("node:fs")
const sharp = require("sharp")

async function resizePhoto() {
  const photo = readFileSync(0)
  const output = await sharp(photo, { limitInputPixels: 64_000_000 })
    .autoOrient()
    .resize(1280, 1280, { fit: "inside", withoutEnlargement: true })
    .flatten({ background: "#ffffff" })
    .jpeg({ quality: 65 })
    .timeout({ seconds: 8 })
    .toBuffer()

  process.stdout.write(output)
}

resizePhoto().catch(() => {
  process.exitCode = 1
})
