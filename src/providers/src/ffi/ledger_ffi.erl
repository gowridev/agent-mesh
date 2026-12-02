-module(ledger_ffi).
-export([
    init_tables/0,
    set_budget/3,
    reserve_tokens/2,
    refund_tokens/2,
    get_budget/1,
    lock_idempotency/2,
    complete_idempotency/3,
    register_agent/2,
    lookup_agent/1,
    sweep_expired/0,
    set_draining/1,
    is_draining/0
]).

-define(BUDGET_TAB, agent_fuse_budgets).
-define(IDEM_TAB, agent_fuse_idempotency).
-define(STATE_TAB, agent_fuse_state).
-define(AGENTS_TAB, agent_fuse_agents).

init_tables() ->
    lists:foreach(fun(T) ->
        case ets:info(T) of
            undefined -> ets:new(T, [named_table, public, set, {write_concurrency, true}]);
            _ -> ok
        end
    end, [?BUDGET_TAB, ?IDEM_TAB, ?STATE_TAB, ?AGENTS_TAB]),
    nil.

now_sec() -> erlang:system_time(second).

set_budget(WfId, Tokens, TtlSec) ->
    init_tables(),
    ets:insert(?BUDGET_TAB, {WfId, Tokens, now_sec() + TtlSec}),
    nil.

get_budget(WfId) ->
    init_tables(),
    Now = now_sec(),
    case ets:lookup(?BUDGET_TAB, WfId) of
        [{WfId, Cur, Exp}] when Exp >= Now -> {ok, Cur};
        _ -> {error, nil}
    end.

reserve_tokens(WfId, Amount) ->
    init_tables(),
    Now = now_sec(),
    case ets:lookup(?BUDGET_TAB, WfId) of
        [] -> {error, 0};
        [{WfId, _, Exp}] when Exp < Now -> ets:delete(?BUDGET_TAB, WfId), {error, 0};
        [{WfId, Cur, _}] when Cur < Amount -> {error, Cur};
        [{WfId, Cur, Exp}] ->
            Next = Cur - Amount,
            case ets:select_replace(?BUDGET_TAB, [{{WfId, Cur, Exp}, [], [{{WfId, Next, Exp}}]}]) of
                1 -> {ok, Next};
                0 -> reserve_tokens(WfId, Amount)
            end
    end.

refund_tokens(WfId, Amount) ->
    init_tables(),
    ets:update_counter(?BUDGET_TAB, WfId, {2, Amount}, {WfId, 0, now_sec() + 3600}),
    nil.

lock_idempotency(Key, TtlSec) ->
    init_tables(),
    case ets:insert_new(?IDEM_TAB, {Key, in_progress, now_sec() + TtlSec}) of
        true -> new_execution;
        false ->
            case ets:lookup(?IDEM_TAB, Key) of
                [{Key, {completed, Ref}, _}] -> {already_completed, Ref};
                _ -> in_progress
            end
    end.

complete_idempotency(Key, Ref, TtlSec) ->
    init_tables(),
    ets:insert(?IDEM_TAB, {Key, {completed, Ref}, now_sec() + TtlSec}),
    nil.

register_agent(AgentId, Subject) ->
    init_tables(),
    ets:insert(?AGENTS_TAB, {AgentId, Subject}),
    nil.

lookup_agent(AgentId) ->
    init_tables(),
    case ets:lookup(?AGENTS_TAB, AgentId) of
        [{AgentId, Subject}] -> {ok, Subject};
        [] -> {error, nil}
    end.

sweep_expired() ->
    init_tables(),
    Now = now_sec(),
    MS = [{{'_', '_', '$1'}, [{'<', '$1', Now}], [true]}],
    ets:select_delete(?BUDGET_TAB, MS) + ets:select_delete(?IDEM_TAB, MS).

set_draining(Bool) -> init_tables(), ets:insert(?STATE_TAB, {draining, Bool}), nil.
is_draining() -> init_tables(), case ets:lookup(?STATE_TAB, draining) of [{draining, true}] -> true; _ -> false end.
