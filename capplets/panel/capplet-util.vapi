/*
 * capplet-util.vapi: binding for the shared capplet helpers
 *
 * Copyright (C) 2026 MATE Developers
 *
 * This program is free software; you can redistribute it and/or
 * modify it under the terms of the GNU General Public License as
 * published by the Free Software Foundation; either version 2 of the
 * License, or (at your option) any later version.
 */

[CCode (cheader_filename = "capplet-util.h")]
namespace Capplet {
	[CCode (cname = "capplet_init")]
	public static void init (GLib.OptionContext? context, [CCode (array_length_pos = 1.9)] ref unowned string[] argv);
}
