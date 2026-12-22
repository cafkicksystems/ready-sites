#!/bin/sh
# تشغيل الاختبار ببيئة فاضية + قايمة مسموحة قصيرة ومكتوبة.
# الهدف: مفيش أي بيانات اعتماد موروثة، لا في العملية ولا في أي عملية بتتولد منها.
#   PATH, HOME, TMPDIR, LANG, TZ, RS_ALLOW_ENV — وبس.
#   (postgres بيضيف LC_MESSAGES بنفسه؛ الاختبار بيسمح بيه وبيقول كده في خرجه.)
# أي متغير تاني بيوصل للاختبار معناه إن التشغيل مش من هنا.
set -eu
DIR=$(cd "$(dirname "$0")" && pwd)
ALLOW="PATH HOME TMPDIR LANG TZ RS_ALLOW_ENV"
echo "launch: env -i $ALLOW"
echo "launch: PATH=$PATH HOME=$HOME TMPDIR=${TMPDIR:-/tmp} LANG=C TZ=${TZ:-Africa/Cairo}"
exec env -i \
  PATH="$PATH" \
  HOME="$HOME" \
  TMPDIR="${TMPDIR:-/tmp}" \
  LANG=C \
  TZ="${TZ:-Africa/Cairo}" \
  RS_ALLOW_ENV="$ALLOW" \
  node "$@"
