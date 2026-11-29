extends Node

signal host_found(host_ip, game_name)

const DISCOVERY_PORT = 47777
const GAME_PORT = 7777
const GAME_NAME = "LAN Coop Throw Game"
const DISCOVERY_MESSAGE = "LAN_COOP_THROW_GAME_DISCOVERY"
const BROADCAST_ADDRESS = "255.255.255.255"

var broadcaster = null
var listener = null
var is_hosting = false
var is_searching = false
var found_hosts = {}
var timer = 0.0


func start_hosting():
	stop_discovery()
	stop_hosting()

	broadcaster = PacketPeerUDP.new()
	broadcaster.set_broadcast_enabled(true)
	broadcaster.set_dest_address(BROADCAST_ADDRESS, DISCOVERY_PORT)
	is_hosting = true


func stop_hosting():
	is_hosting = false

	if broadcaster != null:
		broadcaster.close()
		broadcaster = null


func start_search():
	stop_discovery()

	listener = PacketPeerUDP.new()
	var error = listener.bind(DISCOVERY_PORT)

	if error != OK:
		push_error("UDP search port could not be opened")
		listener = null
		return

	found_hosts.clear()
	is_searching = true


func stop_discovery():
	is_searching = false

	if listener != null:
		listener.close()
		listener = null


func _process(delta):
	if is_hosting and broadcaster != null:
		timer += delta

		if timer >= 1.0:
			timer = 0.0
			var packet = DISCOVERY_MESSAGE + "|" + GAME_NAME + "|" + str(GAME_PORT)
			broadcaster.put_packet(packet.to_utf8_buffer())

	if is_searching and listener != null:
		while listener.get_available_packet_count() > 0:
			var text = listener.get_packet().get_string_from_utf8()
			var sender_ip = listener.get_packet_ip()

			if not text.begins_with(DISCOVERY_MESSAGE):
				continue

			var parts = text.split("|")

			if parts.size() < 3:
				continue

			if not found_hosts.has(sender_ip):
				found_hosts[sender_ip] = true
				host_found.emit(sender_ip, parts[1])
