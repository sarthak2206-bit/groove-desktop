function selectRelease(release, installed, platform="arm64") {
  const version = /^(0|[1-9]\d{0,5})\.(0|[1-9]\d{0,5})\.(0|[1-9]\d{0,5})$/
  if (release.draft !== false || release.prerelease !== false ||
      typeof release.tag_name !== 'string' || !release.tag_name.startsWith('v')) return null
  const next = release.tag_name.slice(1)
  if (!version.test(next) || !version.test(installed)) return null
  const a = next.split('.').map(Number), b = installed.split('.').map(Number)
  const i = a.findIndex((n,j)=>n !== b[j])
  if (i < 0 || a[i] < b[i]) return {current:true}
  const file = 'Groove-' + next + '-' + platform + '.zip'
  const matches = release.assets.filter(item => item.name === file)
  if (matches.length !== 1) return null
  const asset = matches[0]
  if (asset.state !== 'uploaded' || !Number.isSafeInteger(asset.id) || asset.id < 1 ||
      !Number.isSafeInteger(asset.size) || asset.size <= 0 || asset.size > 150000000 ||
      !/^sha256:[0-9a-f]{64}$/.test(asset.digest)) return null
  return {file, id:asset.id, size:asset.size, digest:asset.digest.slice(7), next}
}
if (typeof module !== 'undefined') module.exports = selectRelease
