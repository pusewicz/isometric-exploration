package game

Board :: [ROWS]u64

#assert(COLUMNS < 64)

board_has :: proc(board: ^Board, hex: Hex) -> bool {
  return hex_is_inside(hex) && board[hex.row] >> uint(hex.column) & 1 != 0
}

board_add :: proc(board: ^Board, hex: Hex) {
  if hex_is_inside(hex) {
    board[hex.row] |= 1 << uint(hex.column)
  }
}

board_remove :: proc(board: ^Board, hex: Hex) {
  if hex_is_inside(hex) {
    board[hex.row] &~= 1 << uint(hex.column)
  }
}

board_open :: proc() -> (board: Board) {
  for index in 0 ..< COLUMNS * ROWS {
    if hex := hex_at(index); level_is_open(hex) {
      board_add(&board, hex)
    }
  }
  return board
}

board_add_actor :: proc(board: ^Board, actor: ^Actor) {
  if actor.activity not_in OUT_OF_PLAY {
    board_add(board, actor.hex)
    board_add(board, actor_next(actor))
  }
}

board_remove_actor :: proc(board: ^Board, actor: ^Actor) {
  if actor.activity not_in OUT_OF_PLAY {
    board_remove(board, actor.hex)
    board_remove(board, actor_next(actor))
  }
}

board_people :: proc(state: ^State) -> (board: Board) {
  for index in 0 ..< actor_count(state) {
    board_add_actor(&board, actor_at(state, Actor_Id(index)))
  }
  return board
}

board_others :: proc(state: ^State, except: Actor_Id) -> (board: Board) {
  for index in 0 ..< actor_count(state) {
    if id := Actor_Id(index); id != except {
      board_add_actor(&board, actor_at(state, id))
    }
  }
  return board
}

@(private)
board_spread :: #force_inline proc(cells: u64, row: int) -> u64 {
  return cells | (cells << 1 if row & 1 != 0 else cells >> 1)
}
