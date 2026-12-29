# SPDX-License-Identifier: MIT
# Campaign audio belongs to a scenario, never to its shared tileset.
extends RefCounted

const MAX_CLIPS := 128
const MAX_BYTES := 7*1024*1024

static func valid_row(id: Variant,row: Variant) -> bool:
	return id is String and id.is_valid_int() and int(id)>0 and int(id)<=65535 and str(int(id))==id and \
		row is Array and row.size()==2 and (row[0] is float or row[0] is int) and \
		row[0]>=8000 and row[0]<=48000 and int(row[0])==row[0] and row[1] is String

# Accept only bounded mono PCM from the local reader. Create a minimal WAV
# container for the engine's IMA encoder, discarding all other RIFF chunks.
static func encode(clips: Dictionary) -> Dictionary:
	var packed := {}
	var budget := 24*1024*1024
	if clips.size()>MAX_CLIPS:
		return {}
	for id in clips:
		var row: Variant=clips[id]
		if not valid_row(id,row) or row[1].length()>5592408:
			return {}
		var pcm := Marshalls.base64_to_raw(row[1])
		var rate := int(row[0])
		budget-=pcm.size()
		if pcm.is_empty() or pcm.size()%2 or pcm.size()>rate*180 or budget<0:
			return {}
		var wav := "524946460000000057415645666d742010000000010001000000000000000000020010006461746100000000".hex_decode()
		wav.encode_u32(4,pcm.size()+36)
		wav.encode_u32(24,rate)
		wav.encode_u32(28,rate*2)
		wav.encode_u32(40,pcm.size())
		wav.append_array(pcm)
		var stream := AudioStreamWAV.load_from_buffer(wav,{"compress/mode":1})
		if stream==null or stream.format!=AudioStreamWAV.FORMAT_IMA_ADPCM or stream.stereo:
			return {}
		packed[id]=[rate,Marshalls.raw_to_base64(stream.data)]
	return packed

static func install(m,packet: Variant) -> bool:
	if not packet is Dictionary or packet.size()>MAX_CLIPS:
		return false
	var streams := {}
	var budget := MAX_BYTES
	for id in packet:
		var row: Variant=packet[id]
		if not valid_row(id,row) or row[1].length()>1400000:
			return false
		var data := Marshalls.base64_to_raw(row[1])
		budget-=data.size()
		if data.size()<4 or data.size()>45*int(row[0])+8 or budget<0 or Marshalls.raw_to_base64(data)!=row[1]:
			return false
		var clip := AudioStreamWAV.new()
		clip.format=AudioStreamWAV.FORMAT_IMA_ADPCM
		clip.mix_rate=int(row[0])
		clip.data=data
		streams[int(id)]=clip
	m.audio_packet=packet
	m.audio_streams=streams
	return true
