#!/bin/sh
# يبني dist: الموقع العام وحده، بلا البوابة ولا ملفات العمل.
#
# ويُنسخ ما يُنشر بدلًا من أن يُحذف ما لا يُنشر: فلو أُضيف غدًا
# مجلّد داخلي جديد، لن يُنشر سهوًا لأنه ببساطة غير مذكور هنا.
set -e
rm -rf dist
mkdir -p dist

# الصفحات والأصول العامة
for f in index.html style.css script.js reviews.css reviews.js \
         articles-sheet.js robots.txt sitemap.xml CNAME; do
  [ -f "$f" ] && cp "$f" dist/
done

for d in wanas articles data fonts images; do
  [ -d "$d" ] && cp -r "$d" dist/
done

echo "dist: $(find dist -type f | wc -l) ملف"
