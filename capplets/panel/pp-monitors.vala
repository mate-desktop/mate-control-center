/*
 * pp-monitors.vala: the monitors as the panel numbers them
 *
 * Copyright (C) 2026 MATE Developers
 *
 * This program is free software; you can redistribute it and/or
 * modify it under the terms of the GNU General Public License as
 * published by the Free Software Foundation; either version 2 of the
 * License, or (at your option) any later version.
 */

namespace PanelProperties {

	public class Monitor : Object {
		public int index;
		public string id = "";
		public string connector = "";
		public string name = "";
		public Gdk.Rectangle geometry;
		public bool primary;

		public string label () {
			if (connector != "")
				return name != "" ? C_("Monitor", "%s (%s)").printf (name, connector) : connector;
			if (name != "")
				return _("Monitor %d: %s").printf (index + 1, name);
			return _("Monitor %d").printf (index + 1);
		}

		/* Points a toplevel at this monitor, by connector id when the panel knows it. */
		public void assign (GLib.Settings toplevel) {
			if (id != "" && toplevel.settings_schema.has_key ("monitor-id"))
				toplevel.set_string ("monitor-id", id);
			toplevel.set_int ("monitor", index);
		}

		public string to_string () {
			return "%d|%s|%s|%s|%d,%d,%d,%d|%s".printf (index, id, connector, name, geometry.x, geometry.y,
								      geometry.width, geometry.height, primary.to_string ());
		}
	}

	namespace Monitors {

		/* The panel's own numbering, or the same rule applied to GDK: primary first, then the rest. */
		public GenericArray<Monitor> list (Gdk.Display display) {
			var monitors = new GenericArray<Monitor> ();

			try {
				foreach (var entry in Shell.get_monitors ().get_child_value (0)) {
					var monitor = new Monitor ();
					Gdk.Rectangle geometry = {};

					entry.get ("(isss(iiii)b)", out monitor.index, out monitor.id, out monitor.connector,
						   out monitor.name, out geometry.x, out geometry.y,
						   out geometry.width, out geometry.height, out monitor.primary);
					monitor.geometry = geometry;
					monitors.add (monitor);
				}
				if (monitors.length > 0)
					return monitors;
			} catch (Error e) {
			}

			var primary = display.get_primary_monitor () ?? display.get_monitor (0);
			if (primary != null)
				monitors.add (from_gdk (primary, 0, true));
			for (int i = 0; i < display.get_n_monitors (); i++) {
				var monitor = display.get_monitor (i);

				if (monitor != primary)
					monitors.add (from_gdk (monitor, monitors.length, monitor.is_primary ()));
			}
			return monitors;
		}

		private Monitor from_gdk (Gdk.Monitor gdk_monitor, int index, bool primary) {
			var monitor = new Monitor ();
			var manufacturer = gdk_monitor.manufacturer ?? "";
			var model = gdk_monitor.model ?? "";

			monitor.index = index;
			monitor.primary = primary;
			monitor.geometry = gdk_monitor.geometry;
			monitor.name = model != "" && manufacturer != "" && model.ascii_ncasecmp (manufacturer, manufacturer.length) != 0
				       ? manufacturer + " " + model : model;
			return monitor;
		}

		public unowned Monitor? lookup (GenericArray<Monitor> monitors, int index) {
			for (uint i = 0; i < monitors.length; i++) {
				if (monitors[i].index == index)
					return monitors[i];
			}
			return null;
		}

		public bool same (GenericArray<Monitor> a, GenericArray<Monitor> b) {
			if (a.length != b.length)
				return false;
			for (uint i = 0; i < a.length; i++) {
				if (a[i].to_string () != b[i].to_string ())
					return false;
			}
			return true;
		}
	}
}
