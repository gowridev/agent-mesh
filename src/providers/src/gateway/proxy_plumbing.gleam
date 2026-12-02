import gleam/bytes_tree
import gleam/http.{Options}
import gleam/http/request.{type Request}
import gleam/http/response.{type Response}
import gleam/result
import mist.{type Connection, type ResponseData}

@external(erlang, "proxy_ffi", "start_pool")
pub fn init_pool() -> Nil

@external(erlang, "os", "getenv")
fn erl_getenv(name: String) -> Result(String, a)

pub fn handle_cors(req: Request(Connection), req_id: String) -> Result(Response(ResponseData), Nil) {
  case req.method {
    Options -> Ok(response.new(204) |> attach_headers(req_id) |> response.set_body(mist.Bytes(bytes_tree.new())))
    _ -> Error(Nil)
  }
}

pub fn attach_headers(resp: Response(ResponseData), req_id: String) -> Response(ResponseData) {
  let origin = erl_getenv("ALLOWED_CORS_ORIGINS") |> result.unwrap("http://localhost:8080")
  resp
  |> response.set_header("x-request-id", req_id)
  |> response.set_header("access-control-allow-origin", origin)
  |> response.set_header("access-control-allow-methods", "GET, POST, DELETE, OPTIONS")
  |> response.set_header("access-control-allow-headers", "authorization, content-type, traceparent, mcp-session-id, x-agent-id, x-agent-role, x-workflow-id")
}
