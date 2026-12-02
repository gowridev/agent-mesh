-module(proxy_ffi).
-export([start_pool/0, pooled_post/4]).
-define(POOL_NAME, agent_mesh_upstream_pool).

start_pool() ->
    Options = [{timeout, 25000}, {max_connections, 500}],
    case hackney_pool:start_pool(?POOL_NAME, Options) of
        ok -> nil;
        {error, {already_started, _}} -> nil
    end.

pooled_post(UrlBin, HeadersList, BodyBin, TimeoutMs) ->
    Parsed = uri_string:parse(UrlBin),
    Host = maps:get(host, Parsed, <<>>),
    case Host of
        <<"169.254.169.254">> -> {error, <<"ssrf_metadata_ip_blocked">>};
        <<>> -> {error, <<"invalid_upstream_url">>};
        _ ->
            Opts = [{pool, ?POOL_NAME}, {recv_timeout, TimeoutMs}, {connect_timeout, 5000}, {follow_redirect, false}, with_body],
            case hackney:request(post, UrlBin, HeadersList, BodyBin, Opts) of
                {ok, Status, _RespHeaders, _RespBody} when Status >= 300, Status < 400 ->
                    {error, <<"upstream_redirect_blocked_ssrf">>};
                {ok, Status, RespHeaders, RespBody} ->
                    {ok, {Status, RespHeaders, RespBody}};
                {error, Reason} ->
                    {error, iolist_to_binary(io_lib:format("~p", [Reason]))}
            end
    end.
