#!/bin/sh
# Stands in for the Windows speech process in tests/test_audio.gd. Each line takes a second to "speak".
echo "V fakevoice en-US"
echo "R"
while IFS= read -r line; do
	case "$line" in
		"S "*)
			set -- $line
			sleep 1
			echo "D $2"
			;;
	esac
done
