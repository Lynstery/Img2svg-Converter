#!/bin/bash

ICNS_PATH=$1
echo "ICNS PATH: $1"

# 确保 iconset 目录干净
rm -rf "$PWD/icon.iconset"
iconutil -c iconset "$ICNS_PATH" -o "$PWD/icon.iconset"

# 选最大 PNG
PNG=""
W=0
BEST_W=0
shopt -s nullglob
for f in "$PWD"/icon.iconset/*.png; do
  w=$(identify -format "%w" "$f" 2>/dev/null || echo 0)
  if [[ "${w%.*}" -gt "$BEST_W" ]]; then
    BEST_W="${w%.*}"
    W="${w%.*}"
    PNG="$f"
  fi
done
shopt -u nullglob

if [[ -z "$PNG" ]]; then
  echo "未在 icon.iconset 中找到 PNG，退出。"
  exit 1
fi

echo "PNG   => $PNG (width=$W)"

RAW_SVG="$PWD/Appicon_raw.svg"
SCALED_SVG="$PWD/Appicon_scaled.svg"
OUT_SVG="$PWD/Appicon.svg"

# potrace 输出原始 SVG
magick "$PNG" -colorspace gray -threshold 60% pgm:- | potrace -s -o "$RAW_SVG"

echo "RAW_SVG   => $RAW_SVG"

# 计算缩放系数：把坐标标准化到 24×24
SIZE=24
S=$(echo "scale=12; $SIZE/$W" | bc -l)

# 注入 24×24 的 viewBox + 外层 scale(S)，并去掉 XML/DOCTYPE/metadata/width/height
TARGET_SIZE="$SIZE" SCALE_S="$S" perl -0777 -pe '
  # 去 XML 声明与 DOCTYPE（跨行）
  s/<\?xml.*?\?>\s*//s;
  s/<!DOCTYPE.*?>\s*//s;

  # 去 <metadata>...</metadata>
  s|<metadata>.*?</metadata>\s*||s;

  # 规范 <svg>：移除 width/height；设置/替换 viewBox="0 0 SIZE SIZE"
  my $size = $ENV{TARGET_SIZE} // 24;
  s|<svg\b[^>]*>| my $tag=$&;
     $tag =~ s/\swidth="[^"]*"//g;
     $tag =~ s/\sheight="[^"]*"//g;
     if ($tag =~ /viewBox="/) {
       $tag =~ s/viewBox="[^"]*"/qq(viewBox="0 0 $size $size")/e;
     } else {
       $tag =~ s/<svg/<svg viewBox="0 0 '.$ENV{TARGET_SIZE}.' '.$ENV{TARGET_SIZE}.'"/;
     }
     $tag;
  |e;

  # 在 <svg ...> 之后插入 <g transform="scale(S)">
  my $s = $ENV{SCALE_S} // 1;
  s|(<svg\b[^>]*>)|$1."\n<g transform=\"scale($s)\">"|e;

  # 在 </svg> 前闭合 </g>
  s|</svg>|</g>\n</svg>|;
' "$RAW_SVG" > "$SCALED_SVG"

# SVGO：烘焙 transform、精简路径、移除 width/height
cat > "$PWD/svgo.config.mjs" <<'JS'
export default {
  multipass: true,
  plugins: [
    'removeXMLProcInst',
    'removeDoctype',
    'removeMetadata',
    // 先把 <g> 上的 transform 折叠/规整
    { name: 'convertTransform', params: { } },
    // 再把 transform 真正“烘焙”进 path 坐标
    { name: 'convertPathData', params: { applyTransforms: true, transformPrecision: 6 } },
    'mergePaths',
    'removeHiddenElems',
    'removeDimensions',
    { name: 'removeAttrs', params: { attrs: '(fill|stroke)' } }
  ]
}
JS

svgo "$SCALED_SVG" -o "$OUT_SVG" --config="$PWD/svgo.config.mjs"

echo "SVG => $OUT_SVG"

rm -rf "$PWD/icon.iconset"
rm  "$RAW_SVG"
rm  "$SCALED_SVG"
