FROM ghcr.io/gleam-lang/gleam:v1.7.0-erlang-alpine AS builder
WORKDIR /app
COPY gleam.toml manifest.toml* ./
RUN gleam deps download
COPY src ./src
COPY test ./test
RUN gleam export erlang-shipment

FROM erlang:27-alpine
WORKDIR /opt/agent_fuse
COPY --from=builder /app/build/erlang-shipment .
COPY policies ./policies
EXPOSE 8080 4369
ENTRYPOINT ["/opt/agent_fuse/entrypoint.sh", "run"]
