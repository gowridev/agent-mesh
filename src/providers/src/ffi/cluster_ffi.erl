-module(cluster_ffi).
-export([connect_peers/1, connected_nodes/0]).

connect_peers(PeersCsv) when is_binary(PeersCsv) ->
    Peers = [binary_to_atom(string:trim(P), utf8) || P <- binary:split(PeersCsv, <<",">>, [global]), string:trim(P) =/= <<>>],
    lists:foreach(fun(Node) ->
        net_kernel:connect_node(Node)
    end, Peers),
    length(nodes()).

connected_nodes() ->
    [atom_to_binary(N, utf8) || N <- [node() | nodes()]].
