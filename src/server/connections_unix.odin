#+build darwin, linux
package main

import "core:log"
import "core:sys/posix"

allow_connections :: proc() {
  limit: posix.rlimit
  if posix.getrlimit(.NOFILE, &limit) != .OK {
    return
  }
  limit.rlim_cur = max(limit.rlim_cur, min(limit.rlim_max, MAX_CONNECTIONS + OTHER_FILES))
  if posix.setrlimit(.NOFILE, &limit) != .OK {
    log.warn("The system may refuse some connections: the limit of open files is low")
  }
}

seats_ready :: proc(server: ^Server) -> (readable: [MAX_CONNECTIONS]bool) {
  polls: [MAX_CONNECTIONS]posix.pollfd
  for &seat, index in server.seats {
    polls[index] = {
      fd     = posix.FD(seat.link.socket) if seat.link.state != .Closed else -1,
      events = {.IN},
    }
  }
  if posix.poll(raw_data(polls[:]), len(polls), 0) <= 0 {
    return {}
  }
  for poll, index in polls {
    readable[index] = poll.fd >= 0 && poll.revents != {}
  }
  return readable
}
