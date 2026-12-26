PLUGIN   := x11-titlebar-drag.so
CXX      ?= g++
CXXFLAGS ?= -O2
# Hyprland's headers as system headers, so only this plugin's own warnings show.
# Its input capture header needs libeis, which its own flags leave out.
HYPRLAND := $(patsubst -I%,-isystem %,$(shell pkg-config --cflags hyprland libeis-1.0))

all: $(PLUGIN)

$(PLUGIN): main.cpp Makefile
	$(CXX) -std=c++26 -Wall -Wextra -Wpedantic $(CXXFLAGS) -fPIC -shared $(HYPRLAND) $< -o $@

clean:
	rm -f $(PLUGIN)

.PHONY: all clean
