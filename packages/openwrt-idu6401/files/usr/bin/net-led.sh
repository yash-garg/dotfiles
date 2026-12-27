#!/bin/sh

RED="/sys/class/leds/red:status"
GREEN="/sys/class/leds/green:status"
BLUE="/sys/class/leds/blue:status"

set_led() {
	echo none > "$1/trigger" 2>/dev/null
	if [ "$2" = "on" ]; then
		cat "$1/max_brightness" > "$1/brightness"
	else
		echo 0 > "$1/brightness"
	fi
}

set_led "$BLUE" off
state=""
fails=0

while true; do
	if ping -c 1 -W 2 1.1.1.1 >/dev/null 2>&1 || ping -c 1 -W 2 8.8.8.8 >/dev/null 2>&1; then
		fails=0
		if [ "$state" != "green" ]; then
			set_led "$RED" off
			set_led "$GREEN" on
			state="green"
		fi
	else
		fails=$((fails + 1))
		if ip route 2>/dev/null | grep -q '^default'; then
			if [ "$state" != "yellow" ]; then
				if [ -z "$state" ] || [ "$fails" -ge 2 ]; then
					set_led "$RED" on
					set_led "$GREEN" on
					state="yellow"
				fi
			fi
		else
			if [ "$state" != "red" ]; then
				set_led "$GREEN" off
				set_led "$RED" on
				state="red"
			fi
		fi
	fi
	sleep 5
done
