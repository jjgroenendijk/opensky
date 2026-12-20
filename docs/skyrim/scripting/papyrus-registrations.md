---
type: Game Behaviour
title: Papyrus event registrations
description: What the Creation Kit wiki says about RegisterForLOS, tracked stats, and sleep
  registrations.
tags: [engine, papyrus, events]
---

# Papyrus event registrations

## Line of sight

Source: the Creation Kit wiki pages "RegisterForLOS - Form" and "OnGainLOS - Form". The wiki says
the game does three picks clipped to the camera. An NPC as viewer uses the detection system. The
game saves registrations and throttles the checks, about one pick a frame.

## Tracked stats

The wiki notes that some tracked stats do not send the event in the game. Which ones is not
documented.

## Sleep

`OnSleepStart(afSleepStartTime, afDesiredSleepEndTime)` and `OnSleepStop(abInterrupted)` come from
the Creation Kit wiki "OnSleepStart - Form" (<https://ck.uesp.net/wiki/OnSleepStart_-_Form>). The
times are in game days passed. Waiting sends neither event.
