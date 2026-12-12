extends Node

signal status_changed(message: String)
signal match_state_received(sender_id: String, payload: Dictionary)

# Set these values after deploying Nakama. Use HTTPS and port 443 for a public server.
var server_host := ""
var server_port := 443
var server_scheme := "https"
var server_key := "defaultkey"

var is_host := false
var current_match_id := ""
var local_session_id := ""
var local_user_id := ""

var _nakama: Node
var _client
var _session
var _socket
var _connecting := false

func _ready() -> void:
	_nakama = get_node_or_null("/root/Nakama")

func configure_endpoint(host: String, port: int = 443, scheme: String = "https", api_key: String = "defaultkey") -> void:
	server_host = host.strip_edges()
	server_port = port
	server_scheme = scheme
	server_key = api_key

func _ensure_connected() -> bool:
	if _socket != null and _session != null:
		return true
	if _connecting:
		status_changed.emit("sunucu bağlantısı zaten deneniyor")
		return false
	if server_host.is_empty():
		status_changed.emit("online sunucu adresi henüz ayarlanmadı")
		return false
	if _nakama == null:
		_nakama = get_node_or_null("/root/Nakama")
	if _nakama == null:
		status_changed.emit("Nakama SDK bulunamadı; önce eklentiyi projeye ekle")
		return false

	_connecting = true
	status_changed.emit("hesap doğrulanıyor...")
	_client = _nakama.call("create_client", server_key, server_host, server_port, server_scheme)
	var device_id := _get_persistent_device_id()
	var auth_result = await _client.call("authenticate_device_async", device_id)
	if _is_exception(auth_result):
		_connecting = false
		status_changed.emit("hesap doğrulama başarısız: " + str(auth_result))
		return false
	_session = auth_result
	local_session_id = str(_session.get("session_id"))
	local_user_id = str(_session.get("user_id"))

	_socket = _nakama.call("create_socket_from", _client)
	var socket_result = await _socket.call("connect_async", _session)
	if _is_exception(socket_result):
		_socket = null
		_connecting = false
		status_changed.emit("oyun sunucusuna bağlanılamadı: " + str(socket_result))
		return false
	if not _socket.is_connected("received_match_state", Callable(self, "_on_received_match_state")):
		_socket.connect("received_match_state", Callable(self, "_on_received_match_state"))
	_connecting = false
	status_changed.emit("sunucuya bağlandı")
	return true

func _get_persistent_device_id() -> String:
	var config := ConfigFile.new()
	var path := "user://football_rivals_identity.cfg"
	var device_id := ""
	if config.load(path) == OK:
		device_id = str(config.get_value("identity", "device_id", ""))
	if device_id.is_empty():
		device_id = OS.get_unique_id()
	if device_id.is_empty():
		device_id = Crypto.new().generate_random_bytes(24).hex_encode()
	config.set_value("identity", "device_id", device_id)
	config.save(path)
	return device_id

func create_room() -> String:
	var connected: bool = await _ensure_connected()
	if not connected:
		return ""
	status_changed.emit("oda oluşturuluyor...")
	var result = await _socket.call("create_match_async", "football-rivals-private")
	if _is_exception(result):
		status_changed.emit("oda oluşturulamadı: " + str(result))
		return ""
	current_match_id = str(result.get("id"))
	if current_match_id.is_empty():
		status_changed.emit("sunucu oda kodu döndürmedi")
		return ""
	is_host = true
	status_changed.emit("oda hazır. kodu kuzeninle paylaş")
	return current_match_id

func join_room(match_id: String) -> bool:
	var connected: bool = await _ensure_connected()
	if not connected:
		return false
	status_changed.emit("odaya katılınıyor...")
	var result = await _socket.call("join_match_async", match_id.strip_edges())
	if _is_exception(result):
		status_changed.emit("bu odaya katılınamadı: " + str(result))
		return false
	current_match_id = str(result.get("id"))
	if current_match_id.is_empty():
		current_match_id = match_id.strip_edges()
	is_host = false
	status_changed.emit("odaya bağlandın")
	return true

func send_state(op_code: int, payload: Dictionary) -> void:
	if _socket == null or current_match_id.is_empty():
		return
	var result = await _socket.call("send_match_state_async", current_match_id, op_code, JSON.stringify(payload))
	if _is_exception(result):
		status_changed.emit("bağlantı aktarım hatası")

func _on_received_match_state(match_data) -> void:
	var parsed = JSON.parse_string(str(match_data.get("data")))
	if not parsed is Dictionary:
		return
	var presence = match_data.get("user_presence")
	var sender_id := ""
	if presence != null:
		sender_id = str(presence.get("session_id"))
	if presence != null and str(presence.get("user_id")) == local_user_id:
		return
	match_state_received.emit(sender_id, parsed)

func _is_exception(result) -> bool:
	if result == null:
		return true
	if result is Object and result.has_method("is_exception"):
		return bool(result.call("is_exception"))
	return false
