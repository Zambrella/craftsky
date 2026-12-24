# syntax=docker/dockerfile:1.7
FROM node:26.15.0-alpine@sha256:df75aada7d777a1df91caffb68473c444bd6c9704280d878e6d66b4f638a58d3 AS admin-build
WORKDIR /admin
COPY admin/package.json admin/package-lock.json ./
RUN npm ci --no-audit --no-fund
COPY admin/ ./
# Console tests share CPU with the Go compiler on Render.
RUN npm test -- --no-file-parallelism --testTimeout 20000 && npm run build

FROM golang:1.27.5-alpine3.24@sha256:73ccbb50bd7aee45389a12248d61e76f144a841429551fd6208201b535b09868 AS build-base
WORKDIR /src
RUN test "$(go env GOVERSION)" = "go1.27.5"
COPY go.mod go.sum ./
RUN go mod download
COPY . .

FROM build-base AS production-build
RUN test "$(wc -l < VERSION)" -eq 1 \
 && grep -Eq '^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$' VERSION \
 && VERSION="$(cat VERSION)" \
 && mkdir -p /out \
 && CGO_ENABLED=0 go build -trimpath -ldflags="-s -w -X social.craftsky/appview/internal/buildinfo.version=${VERSION}" -o /out/appview ./cmd/appview \
 && CGO_ENABLED=0 go build -trimpath -ldflags="-s -w -X social.craftsky/appview/internal/buildinfo.version=${VERSION}" -o /out/cli ./cmd/cli

FROM build-base AS evidence-build
RUN test "$(wc -l < VERSION)" -eq 1 \
 && grep -Eq '^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$' VERSION \
 && VERSION="$(cat VERSION)" \
 && mkdir -p /evidence \
 && CGO_ENABLED=0 go build -trimpath -ldflags="-X social.craftsky/appview/internal/buildinfo.version=${VERSION}" -o /evidence/appview ./cmd/appview \
 && CGO_ENABLED=0 go build -trimpath -ldflags="-X social.craftsky/appview/internal/buildinfo.version=${VERSION}" -o /evidence/cli     ./cmd/cli \
 && CGO_ENABLED=0 go list -deps ./cmd/appview > /evidence/appview-deps.txt \
 && CGO_ENABLED=0 go list -deps ./cmd/cli     > /evidence/cli-deps.txt

FROM build-base AS media-evidence-build
RUN mkdir -p /media-evidence \
 && CGO_ENABLED=0 go test -c -trimpath -o /media-evidence/api.test ./internal/api

# Same-source, same-toolchain unstripped companions used only to prove whether
# a package/symbol is linked when govulncheck's stripped-binary scan is less
# precise. This stage is exported by appview-check and is not part of runtime.
FROM scratch AS audit-evidence
COPY --from=evidence-build /evidence/ /

FROM alpine:3.24@sha256:28bd5fe8b56d1bd048e5babf5b10710ebe0bae67db86916198a6eec434943f8b AS runtime-base
RUN addgroup -S app && adduser -S -s /bin/sh -G app app \
 && apk add --no-cache ca-certificates
WORKDIR /app
USER app

# Test-only evidence target. It uses the exact release runtime base and the
# same-builder API test binary, but is never copied into the shipped image.
FROM runtime-base AS media-decode-evidence
COPY --from=media-evidence-build /media-evidence/api.test /evidence/api.test
ENTRYPOINT ["/evidence/api.test"]

FROM runtime-base AS production
COPY --from=admin-build /admin/dist /app/admin/dist
COPY --from=production-build /out/appview /app/appview
COPY --from=production-build /out/cli     /app/cli
COPY migrations /app/migrations
COPY pre-deploy.sh /app/pre-deploy.sh
COPY backfill-launch-plus.sh /app/backfill-launch-plus.sh
EXPOSE 8080
ENTRYPOINT ["/bin/sh", "-ec", "if [ \"$1\" = prod ]; then /bin/sh /app/pre-deploy.sh startup; fi; exec /app/appview \"$@\"", "appview"]
CMD ["prod"]
