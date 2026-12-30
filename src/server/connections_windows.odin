package main

import "core:sys/windows"

allow_connections :: proc() {}

seats_ready :: proc(server: ^Server) -> (readable: [MAX_CONNECTIONS]bool) {
  polls: [MAX_CONNECTIONS]windows.WSA_POLLFD
  for &seat, index in server.seats {
    polls[index] = {
      fd     = windows.SOCKET(seat.link.socket) if seat.link.state != .Closed else windows.INVALID_SOCKET,
      events = windows.POLLIN,
    }
  }
  if windows.WSAPoll(raw_data(polls[:]), len(polls), 0) <= 0 {
    return {}
  }
  for poll, index in polls {
    readable[index] = poll.fd != windows.INVALID_SOCKET && poll.revents != 0
  }
  return readable
}
