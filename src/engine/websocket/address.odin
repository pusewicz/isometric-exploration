#+build !js
package websocket

import "core:fmt"
import "core:net"
import "core:strings"

SECURE_PORT :: "443"
PLAIN_PORT :: "80"

Address :: struct {
  name:   string,
  host:   string,
  target: string,
  secure: bool,
}

address_parse :: proc(
  text: string,
  allocator := context.temp_allocator,
) -> (
  address: Address,
  ok: bool,
) {
  rest := strings.trim_space(text)
  scheme: string
  if end := strings.index(rest, "://"); end >= 0 {
    scheme = strings.to_lower(rest[:end], allocator)
    rest = rest[end + len("://"):]
  }
  if end := strings.index_any(rest, "/?#"); end >= 0 {
    rest = rest[:end]
  }
  port: string
  address.name, port = name_and_port(rest)
  switch scheme {
  case "https", "wss":
    address.secure = true
  case "http", "ws":
    address.secure = false
  case "":
    address.secure = port == "" || port == SECURE_PORT
  case:
    return {}, false
  }
  if address.name == "" {
    return {}, false
  }
  address.host = rest
  if port == "" {
    port = SECURE_PORT if address.secure else PLAIN_PORT
  }
  address.target = fmt.aprintf("%s:%s", address.name, port, allocator = allocator)
  return address, true
}

@(private = "file")
name_and_port :: proc(text: string) -> (name, port: string) {
  end := strings.last_index_byte(text, ':')
  if end < 0 || end + 1 == len(text) {
    return strings.trim_suffix(text, ":"), ""
  }
  for letter in text[end + 1:] {
    if letter < '0' || letter > '9' {
      return text, ""
    }
  }
  return text[:end], text[end + 1:]
}

dial :: proc(address: Address) -> (socket: net.TCP_Socket, fault: string) {
  outer, error := net.dial_tcp(address.target)
  if error != nil {
    return {}, fmt.tprintf("%v", error)
  }
  if !address.secure {
    return outer, ""
  }
  return secure_begin(outer, address.name)
}
