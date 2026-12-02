-module(pg_ffi).
-export([ensure_started/0, join/2, leave/2, get_members/1, broadcast/2]).

ensure_started() ->
    case pg:start_link() of
        {ok, _Pid} -> nil;
        {error, {already_started, _Pid}} -> nil
    end.

join(Group, Pid) when is_binary(Group), byte_size(Group) =< 256 ->
    ensure_started(),
    ok = pg:join(Group, Pid),
    nil.

leave(Group, Pid) when is_binary(Group) ->
    ensure_started(),
    ok = pg:leave(Group, Pid),
    nil.

get_members(Group) when is_binary(Group) ->
    ensure_started(),
    pg:get_members(Group).

broadcast(Group, Msg) when is_binary(Group) ->
    Members = get_members(Group),
    lists:foreach(fun(Pid) -> Pid ! Msg end, Members),
    length(Members).
