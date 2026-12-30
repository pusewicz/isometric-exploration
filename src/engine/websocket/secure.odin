#+build !js
package websocket

import "core:crypto/tls"
import "core:fmt"
import "core:net"
import "core:sync"
import "core:thread"
import "core:time"

@(private = "file")
HANDSHAKE_LIMIT :: 10 * time.Second

@(private = "file")
Bridge :: struct {
  secure: tls.Socket,
  outer:  net.TCP_Socket,
  far:    net.TCP_Socket,
  ends:   int,
  sent:   [4 * 1024]u8,
  heard:  [16 * 1024]u8,
}

@(private)
secure_begin :: proc(
  outer: net.TCP_Socket,
  name: string,
) -> (
  near: net.TCP_Socket,
  fault: string,
) {
  net.set_option(outer, .Receive_Timeout, HANDSHAKE_LIMIT)
  net.set_option(outer, .TCP_Nodelay, true)
  bridge := new(Bridge)
  bridge.outer = outer
  if error := tls.client_handshake(&bridge.secure, outer, name); error != nil {
    net.close(outer)
    free(bridge)
    return {}, fmt.tprintf("TLS: %v", error)
  }
  net.set_option(outer, .Receive_Timeout, time.Duration(0))
  far, paired := net.TCP_Socket{}, false
  near, far, paired = local_pair()
  if !paired {
    tls.close(&bridge.secure)
    free(bridge)
    return {}, "TLS: no local connection"
  }
  bridge.far = far
  bridge.ends = 2
  for run in ([?]proc(_: rawptr){bridge_send, bridge_receive}) {
    if thread.create_and_start_with_data(bridge, run, self_cleanup = true) == nil {
      bridge_end(bridge)
    }
  }
  return near, ""
}

@(private = "file")
local_pair :: proc() -> (near, far: net.TCP_Socket, ok: bool) {
  listener, listen_error := net.listen_tcp({net.IP4_Loopback, 0}, 1)
  if listen_error != nil {
    return
  }
  defer net.close(listener)
  place, place_error := net.bound_endpoint(listener)
  if place_error != nil {
    return
  }
  dial_error: net.Network_Error
  near, dial_error = net.dial_tcp(place)
  if dial_error != nil {
    return
  }
  own, own_error := net.bound_endpoint(near)
  peer: net.Endpoint
  accept_error: net.Accept_Error
  far, peer, accept_error = net.accept_tcp(listener)
  if accept_error != nil {
    net.close(near)
    return
  }
  if own_error != nil || peer != own {
    net.close(near)
    net.close(far)
    return
  }
  net.set_option(far, .TCP_Nodelay, true)
  return near, far, true
}

@(private = "file")
bridge_send :: proc(data: rawptr) {
  bridge := (^Bridge)(data)
  for {
    count, error := net.recv_tcp(bridge.far, bridge.sent[:])
    if error != nil || count == 0 {
      break
    }
    if _, fault := tls.send(&bridge.secure, bridge.sent[:count]); fault != nil {
      break
    }
  }
  bridge_end(bridge)
}

@(private = "file")
bridge_receive :: proc(data: rawptr) {
  bridge := (^Bridge)(data)
  for {
    count, fault := tls.recv(&bridge.secure, bridge.heard[:])
    if count > 0 {
      if _, error := net.send_tcp(bridge.far, bridge.heard[:count]); error != nil {
        break
      }
    }
    if fault != nil {
      break
    }
  }
  bridge_end(bridge)
}

@(private = "file")
bridge_end :: proc(bridge: ^Bridge) {
  net.shutdown(bridge.outer, .Both)
  net.shutdown(bridge.far, .Both)
  if sync.atomic_sub(&bridge.ends, 1) == 1 {
    tls.close(&bridge.secure)
    net.close(bridge.far)
    free(bridge)
  }
}
