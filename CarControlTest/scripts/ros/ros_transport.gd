class_name RosTransport
extends RefCounted

## 抽象传输层，便于运行期使用 Godot WebSocketPeer、测试期注入 Mock 传输

enum ReadyState {
	CLOSED,
	CONNECTING,
	OPEN,
	CLOSING,
}


func connect_url(_url: String) -> Error:
	return ERR_UNAVAILABLE


func close(_code: int = 1000, _reason: String = "") -> void:
	pass


func poll() -> void:
	pass


func get_ready_state() -> ReadyState:
	return ReadyState.CLOSED


func send_text(_text: String) -> Error:
	return ERR_UNAVAILABLE


func pop_incoming_texts() -> Array[String]:
	return []


func get_close_code() -> int:
	return -1


func get_close_reason() -> String:
	return ""


class WebSocketRosTransport extends RosTransport:
	var _peer: WebSocketPeer = null

	func connect_url(url: String) -> Error:
		close(1000, "reconnect")
		_peer = WebSocketPeer.new()
		_peer.inbound_buffer_size = 262144
		_peer.outbound_buffer_size = 131072
		var err := _peer.connect_to_url(url)
		if err != OK:
			_peer = null
		return err

	func close(code: int = 1000, reason: String = "") -> void:
		if _peer != null:
			var st := _peer.get_ready_state()
			if st == WebSocketPeer.STATE_OPEN or st == WebSocketPeer.STATE_CONNECTING:
				_peer.close(code, reason)
				_peer.poll()
			_peer = null

	func poll() -> void:
		if _peer != null:
			_peer.poll()

	func get_ready_state() -> ReadyState:
		if _peer == null:
			return ReadyState.CLOSED
		match _peer.get_ready_state():
			WebSocketPeer.STATE_CONNECTING:
				return ReadyState.CONNECTING
			WebSocketPeer.STATE_OPEN:
				return ReadyState.OPEN
			WebSocketPeer.STATE_CLOSING:
				return ReadyState.CLOSING
			_:
				return ReadyState.CLOSED

	func send_text(text: String) -> Error:
		if _peer == null or _peer.get_ready_state() != WebSocketPeer.STATE_OPEN:
			return ERR_CONNECTION_ERROR
		return _peer.send_text(text)

	func pop_incoming_texts() -> Array[String]:
		var out: Array[String] = []
		if _peer == null or _peer.get_ready_state() != WebSocketPeer.STATE_OPEN:
			return out
		while _peer.get_available_packet_count() > 0:
			var pkt := _peer.get_packet()
			if _peer.was_string_packet():
				out.append(pkt.get_string_from_utf8())
		return out

	func get_close_code() -> int:
		if _peer == null:
			return -1
		return _peer.get_close_code()

	func get_close_reason() -> String:
		if _peer == null:
			return ""
		return _peer.get_close_reason()
