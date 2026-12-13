-- RK3288 AIO tablets: the internal ES8323 codec wedges its I2C bus when an audio stream starts/stops, and merely
-- probing it (mixer reads) costs one 1 s timeout per access. Keep PipeWire away from it; USB audio devices are used.
rule = {
  matches = {
    {
      { "device.name", "matches", "alsa_card.platform-*" },
    },
  },
  apply_properties = {
    ["device.disabled"] = true,
  },
}
table.insert(alsa_monitor.rules, rule)
