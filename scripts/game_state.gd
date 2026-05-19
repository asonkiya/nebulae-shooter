extends Node
# Autoload singleton — persists between scene changes

var star_seed: int = 0
var peer_order: Array[int] = []   # peer IDs in join order, index 0 = host (peer 1)
