const { readFileSync } = require("node:fs")
const sharp = require("sharp")

async function resizePhoto() {
  const photo = readFileSync(0)
  const size = Number(process.argv[2])
  const output = await sharp(photo, { limitInputPixels: 64_000_000 })
    .autoOrient()
    .resize(size, size, { fit: "inside", withoutEnlargement: true })
    .flatten({ background: "#ffffff" })
    .jpeg({ quality: 65 })
    .timeout({ seconds: 8 })
    .toBuffer()

  process.stdout.write(output)
}

resizePhoto().catch(() => {
  process.exitCode = 1
})
