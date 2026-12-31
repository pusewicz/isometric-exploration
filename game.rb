# frozen_string_literal: true

GAME = {
  id: "dry-fathom",
  name: "Dry Fathom",
  window_title: "Dry Fathom",
  bundle_id: "com.example.dry-fathom",
  version: "0.1.0"
}.freeze

REFERENCE_SCENES = {
  "play" => %w[--seed 7 --from 8],
  "menu" => %w[--seed 7 --paused],
  "fight" => %w[--seed 10 --from 46.6]
}.freeze

REFERENCE_LOOKS = {
  "morning" => { mood: "morning", place: 4, at: 8 },
  "storm" => { mood: "night", weather: "storm", place: 4, at: 2.05 },
  "night" => { mood: "night", place: 4, at: 6 }
}.freeze

SPEED_LIMITS = { "rules" => 5.0, "frame" => 300.0, "morning" => 300.0 }.freeze
