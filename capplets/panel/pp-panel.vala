/*
 * pp-panel.vala: client for the org.mate.Panel.Shell D-Bus interface
 *
 * Copyright (C) 2026 MATE Developers
 *
 * This program is free software; you can redistribute it and/or
 * modify it under the terms of the GNU General Public License as
 * published by the Free Software Foundation; either version 2 of the
 * License, or (at your option) any later version.
 */

namespace PanelProperties.Shell {

	public const string BUS_NAME = "org.mate.Panel";
	public const string PATH = "/org/mate/panel/Shell";
	public const string IFACE = "org.mate.Panel.Shell";

	private const int CALL_TIMEOUT_MS = 3000;

	private Variant call (string method, Variant? parameters, VariantType? reply_type) throws Error {
		var connection = Bus.get_sync (BusType.SESSION);

		try {
			return connection.call_sync (BUS_NAME, PATH, IFACE, method, parameters, reply_type,
						     DBusCallFlags.NO_AUTO_START, CALL_TIMEOUT_MS, null);
		} catch (Error e) {
			if (e is DBusError.UNKNOWN_METHOD ||
			    e is DBusError.UNKNOWN_OBJECT ||
			    e is DBusError.UNKNOWN_INTERFACE)
				throw new IOError.NOT_SUPPORTED (_("The running panel does not support this feature. Please update MATE Panel."));
			if (e is DBusError.ACCESS_DENIED)
				throw new IOError.PERMISSION_DENIED (_("The panels have been locked down by your administrator."));
			if (e is DBusError.SERVICE_UNKNOWN || e is DBusError.NAME_HAS_NO_OWNER)
				throw new IOError.NOT_CONNECTED (_("The panel is not running."));
			throw e;
		}
	}

	public bool is_running () {
		try {
			var connection = Bus.get_sync (BusType.SESSION);
			var result = connection.call_sync ("org.freedesktop.DBus", "/org/freedesktop/DBus",
							   "org.freedesktop.DBus", "NameHasOwner",
							   new Variant ("(s)", BUS_NAME),
							   new VariantType ("(b)"), DBusCallFlags.NONE,
							   CALL_TIMEOUT_MS, null);
			return result.get_child_value (0).get_boolean ();
		} catch (Error e) {
			return false;
		}
	}

	public string[] get_objects (string toplevel_id) throws Error {
		var result = call ("GetObjects", new Variant ("(s)", toplevel_id), new VariantType ("(as)"));

		return result.get_child_value (0).dup_strv ();
	}

	public bool move_object (string object_id, int direction) throws Error {
		var result = call ("MoveObject", new Variant ("(si)", object_id, direction), new VariantType ("(b)"));

		return result.get_child_value (0).get_boolean ();
	}

	public void add_to_panel (string toplevel_id) throws Error {
		call ("AddToPanel", new Variant ("(s)", toplevel_id), null);
	}

	public bool show_properties (string object_id) throws Error {
		var result = call ("ShowProperties", new Variant ("(s)", object_id), new VariantType ("(b)"));

		return result.get_child_value (0).get_boolean ();
	}

	public Variant get_monitors () throws Error {
		return call ("GetMonitors", null, new VariantType ("(a(isss(iiii)b))"));
	}
}
