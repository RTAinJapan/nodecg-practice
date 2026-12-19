# 練習環境用のイメージ。
#   - NodeCG 本体: layouts/docker/nodecg/Dockerfile でビルドしたもの (NODECG_BASE)
#   - バンドル: layouts をビルドした結果と本番用の依存だけ
#   - スタブ: layouts/src/extension/debug/fake-{obs,wing,tracker}.ts を依存込みの JS 1 本ずつに
#     まとめたもの (fake-tracker.ts があるのは rtainjapan-layouts #876 以降)
#   - practice/: compose.yml など (インスタンスはここから compose.yml を取り出して使う)
#
# ビルドコンテキストは練習用リポジトリのルートで、layouts/ に rtainjapan-layouts を
# チェックアウトしておく (.github/workflows/build.yml を参照)。

ARG NODECG_BASE=nodecg-base:local

FROM node:26 AS build

ENV PUPPETEER_SKIP_DOWNLOAD=true
WORKDIR /src

COPY layouts/ ./
RUN npm ci --no-audit --no-fund
RUN npm run schema-types && npm run build

# スタブ。fake-*.ts は ws などの CommonJS に依存するので、ESM の中で require を使えるようにする
RUN npx esbuild \
		src/extension/debug/fake-obs.ts \
		src/extension/debug/fake-wing.ts \
		src/extension/debug/fake-tracker.ts \
		--bundle --platform=node --format=esm --target=node26 \
		--banner:js="import {createRequire as __cr} from 'node:module'; const require = __cr(import.meta.url);" \
		--outdir=/out/stubs --out-extension:.js=.mjs

# NodeCG が実行時に読むものだけを集めて、本番用の依存を入れ直す
RUN mkdir -p /out/bundle/shared \
	&& cp -r package.json package-lock.json configschema.json \
		dashboard graphics extension schemas spotify-callback /out/bundle/ \
	&& cp -r shared/dist /out/bundle/shared/
WORKDIR /out/bundle
RUN npm ci --omit=dev --ignore-scripts --no-audit --no-fund


FROM ${NODECG_BASE}

ARG LAYOUTS_REF=unknown
ARG LAYOUTS_SHA=unknown
LABEL org.opencontainers.image.revision="${LAYOUTS_SHA}" \
	org.opencontainers.image.version="${LAYOUTS_REF}" \
	org.opencontainers.image.description="rtainjapan-layouts practice environment"

COPY --from=build /out/bundle /opt/nodecg/bundles/rtainjapan-layouts
COPY --from=build /out/stubs /opt/stubs
COPY practice/ /opt/practice/
RUN printf '%s %s\n' "${LAYOUTS_REF}" "${LAYOUTS_SHA}" > /opt/practice/VERSION

WORKDIR /opt/nodecg
EXPOSE 9090/tcp
CMD ["node", "--enable-source-maps", "/opt/nodecg/index.js"]
