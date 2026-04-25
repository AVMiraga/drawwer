cd drawwer-core/

NAME="drawwer_core"
HEADERPATH="out/${NAME}FFI.h"
TARGETDIR="../target"
OUTDIR="../drawwer-desktop"
RELDIR="release"
STATIC_LIB_NAME="lib${NAME}.a"
NEW_HEADER_DIR="out/include"
TARGET_ARCH="aarch64-apple-darwin"

cargo build --target ${TARGET_ARCH} --release
cargo run --bin uniffi-bindgen generate --library ${TARGETDIR}/${TARGET_ARCH}/${RELDIR}/lib${NAME}.a --language swift --out-dir out

mkdir -p "${NEW_HEADER_DIR}"
cp "${HEADERPATH}" "${NEW_HEADER_DIR}/"
cp "out/${NAME}FFI.modulemap" "${NEW_HEADER_DIR}/module.modulemap"

rm -rf "${OUTDIR}/${NAME}_framework.xcframework"

xcodebuild -create-xcframework \
    -library "${TARGETDIR}/${TARGET_ARCH}/${RELDIR}/${STATIC_LIB_NAME}" \
    -headers "${NEW_HEADER_DIR}" \
    -output "${OUTDIR}/${NAME}_framework.xcframework"

rm -rf "${NEW_HEADER_DIR}"