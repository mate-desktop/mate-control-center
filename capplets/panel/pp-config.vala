/*
 * pp-config.vala: GSettings backed model of the MATE panel configuration
 *
 * Copyright (C) 2026 MATE Developers
 *
 * This program is free software; you can redistribute it and/or
 * modify it under the terms of the GNU General Public License as
 * published by the Free Software Foundation; either version 2 of the
 * License, or (at your option) any later version.
 */

namespace PanelProperties {

	/* Values of the org.mate.panel.toplevel orientation enum. */
	public const int ORIENT_TOP = 1;
	public const int ORIENT_RIGHT = 2;
	public const int ORIENT_BOTTOM = 4;
	public const int ORIENT_LEFT = 8;

	public enum Align { START, CENTER, END }

	/* One item on a panel, as described by its org.mate.panel.object settings. */
	public class PanelObject : Object {
		public string id;
		public string name;
		public GLib.Icon icon;
		public string type;
		public string? launcher;
		public Align align;
		public int index;
		public int position;
		public bool locked;

		public bool can_edit (bool panel_running) {
			return type == "launcher" || (type == "drawer" && panel_running);
		}
	}

	namespace Config {

		private const string SCHEMA = "org.mate.panel";
		private const string TOPLEVELS = "/org/mate/panel/toplevels/";

		private class AppletInfo {
			public string name;
			public string? icon;
		}

		private HashTable<string, AppletInfo>? applet_info = null;

		public GLib.Settings general () {
			return new GLib.Settings.with_path (SCHEMA, "/org/mate/panel/general/");
		}

		public GLib.Settings toplevel (string id) {
			return new GLib.Settings.with_path (SCHEMA + ".toplevel", TOPLEVELS + id + "/");
		}

		public GLib.Settings background (string id) {
			return new GLib.Settings.with_path (SCHEMA + ".toplevel.background", TOPLEVELS + id + "/background/");
		}

		public GLib.Settings object (string id) {
			return new GLib.Settings.with_path (SCHEMA + ".object", "/org/mate/panel/objects/" + id + "/");
		}

		private SettingsSchema? lookup_schema (string id) {
			var source = SettingsSchemaSource.get_default ();

			return source != null ? source.lookup (id, true) : null;
		}

		public bool available () {
			foreach (unowned string suffix in new string[] { "", ".toplevel", ".toplevel.background", ".object" }) {
				if (lookup_schema (SCHEMA + suffix) == null)
					return false;
			}
			return true;
		}

		private void reset (GLib.Settings settings) {
			foreach (unowned string key in settings.settings_schema.list_keys ())
				settings.reset (key);
		}

		private void reset_toplevel (string id) {
			reset (toplevel (id));
			reset (background (id));
		}

		private string[] get_list (string key) {
			return general ().get_strv (key);
		}

		private void set_list (string key, string[] items) {
			general ().set_strv (key, items);
			GLib.Settings.sync ();
		}

		private void remove_from_list (string key, string id) {
			string[] items = {};

			foreach (unowned string item in get_list (key)) {
				if (item != id)
					items += item;
			}
			set_list (key, items);
		}

		/* The panels, without the toplevels that drawers own. */
		public string[] toplevel_ids () {
			var attached = new GenericSet<string> (str_hash, str_equal);
			string[] result = {};

			foreach (unowned string id in get_list ("object-id-list"))
				attached.add (object (id).get_string ("attached-toplevel-id"));
			foreach (unowned string id in get_list ("toplevel-id-list")) {
				if (!attached.contains (id))
					result += id;
			}
			return result;
		}

		public string toplevel_label (string id, GenericArray<Monitor> monitors) {
			var settings = toplevel (id);
			var name = settings.get_string ("name");

			if (name != "")
				return name;

			int orientation = settings.get_enum ("orientation");
			unowned string edge = orientation == ORIENT_RIGHT ? C_("Orientation", "Right")
					    : orientation == ORIENT_BOTTOM ? C_("Orientation", "Bottom")
					    : orientation == ORIENT_LEFT ? C_("Orientation", "Left")
					    : C_("Orientation", "Top");
			int index = settings.get_int ("monitor");
			unowned Monitor? monitor = Monitors.lookup (monitors, index);

			return _("%s Panel, %s").printf (edge, monitor != null ? monitor.label () : _("Monitor %d").printf (index + 1));
		}

		/* Creates a panel on the first free screen edge, primary monitor first. */
		public string toplevel_create (GenericArray<Monitor> monitors) {
			string[] all = get_list ("toplevel-id-list");
			int n_monitors = int.max (1, (int) monitors.length);
			int[] filled = new int[n_monitors];
			string id = "toplevel-0";

			foreach (unowned string existing in all) {
				var settings = toplevel (existing);
				int m = settings.get_int ("monitor");

				if (m >= 0 && m < n_monitors)
					filled[m] |= settings.get_enum ("orientation");
			}
			for (int i = 1; id in all; i++)
				id = "toplevel-%d".printf (i);

			reset_toplevel (id);
			var settings = toplevel (id);
			settings.set_int ("screen", 0);

			for (int m = 0; m < n_monitors; m++) {
				int edge = 0;

				foreach (int candidate in new int[] { ORIENT_TOP, ORIENT_BOTTOM, ORIENT_RIGHT, ORIENT_LEFT }) {
					if ((filled[m] & candidate) == 0) {
						edge = candidate;
						break;
					}
				}
				if (edge == 0)
					continue;

				unowned Monitor? chosen = Monitors.lookup (monitors, m);
				if (chosen != null)
					chosen.assign (settings);
				else
					settings.set_int ("monitor", m);
				settings.set_enum ("orientation", edge);
				break;
			}
			GLib.Settings.sync ();

			all += id;
			set_list ("toplevel-id-list", all);
			return id;
		}

		/* Removes a toplevel with its items and, recursively, their drawers. */
		private void delete_toplevel (string toplevel_id, bool cleanup) {
			string[] keep = {};
			string[] removed = {};

			foreach (unowned string id in get_list ("object-id-list")) {
				if (object (id).get_string ("toplevel-id") == toplevel_id)
					removed += id;
				else
					keep += id;
			}
			set_list ("object-id-list", keep);

			foreach (unowned string id in removed) {
				var attached = object (id).get_string ("attached-toplevel-id");

				if (attached != "")
					delete_toplevel (attached, cleanup);
				if (cleanup)
					reset (object (id));
			}

			remove_from_list ("toplevel-id-list", toplevel_id);
			if (cleanup)
				reset_toplevel (toplevel_id);
			GLib.Settings.sync ();
		}

		/* Refuses to delete the last panel. A running panel cleans up the keys itself. */
		public bool toplevel_delete (string id, bool panel_running) {
			string[] visible = toplevel_ids ();

			if (visible.length < 2 || !(id in visible))
				return false;

			delete_toplevel (id, !panel_running);
			return true;
		}

		public void reset_all (bool panel_running) {
			string[] objects = get_list ("object-id-list");
			string[] toplevels = get_list ("toplevel-id-list");

			set_list ("object-id-list", {});
			set_list ("toplevel-id-list", {});

			if (!panel_running) {
				foreach (unowned string id in objects)
					reset (object (id));
				foreach (unowned string id in toplevels)
					reset_toplevel (id);
				GLib.Settings.sync ();
				return;
			}

			/* Stay alive until the panel is restarted, even if the window closes. */
			var application = GLib.Application.get_default ();
			application.hold ();
			Timeout.add (1000, () => {
				try {
					Process.spawn_async (null, { "mate-panel", "--replace" }, null,
							     SpawnFlags.SEARCH_PATH | SpawnFlags.STDOUT_TO_DEV_NULL | SpawnFlags.STDERR_TO_DEV_NULL,
							     null, null);
				} catch (SpawnError e) {
					warning ("Could not restart the panel: %s", e.message);
				}
				application.release ();
				return Source.REMOVE;
			});
		}

		private unowned HashTable<string, AppletInfo> applets () {
			if (applet_info != null)
				return applet_info;

			applet_info = new HashTable<string, AppletInfo> (str_hash, str_equal);

			/* Lowest priority first, so that later directories override earlier ones. */
			string[] roots = {};
			unowned string[] dirs = Environment.get_system_data_dirs ();
			for (int i = dirs.length - 1; i >= 0; i--)
				roots += Path.build_filename (dirs[i], "mate-panel", "applets");
			roots += Path.build_filename (Environment.get_user_data_dir (), "mate-panel", "applets");

			foreach (unowned string root in roots) {
				try {
					var dir = Dir.open (root);
					unowned string? file;

					while ((file = dir.read_name ()) != null) {
						if (file.has_suffix (".mate-panel-applet"))
							load_applet_file (Path.build_filename (root, file));
					}
				} catch (FileError e) {
				}
			}
			return applet_info;
		}

		private void load_applet_file (string path) {
			var key_file = new KeyFile ();
			string factory;

			try {
				key_file.load_from_file (path, KeyFileFlags.NONE);
				factory = key_file.get_string ("Applet Factory", "Id");
			} catch (Error e) {
				return;
			}

			foreach (unowned string group in key_file.get_groups ()) {
				if (group == "Applet Factory")
					continue;

				var info = new AppletInfo ();
				try {
					info.name = key_file.get_locale_string (group, "Name", null);
				} catch (KeyFileError e) {
					info.name = group;
				}
				try {
					info.icon = key_file.get_string (group, "Icon");
				} catch (KeyFileError e) {
				}
				applet_info.replace (factory + "::" + group, info);
			}
		}

		private string launchers_dir () {
			return Path.build_filename (Environment.get_user_config_dir (), "mate", "panel2.d", "default", "launchers");
		}

		/* A launcher location is a URI, an absolute path, a file in the user's launcher folder or a desktop id. */
		private DesktopAppInfo? resolve_launcher (string location, out string? path) {
			path = null;
			if (location == "")
				return null;

			if (location.has_prefix ("file://")) {
				try {
					path = Filename.from_uri (location);
				} catch (ConvertError e) {
				}
			} else if (Path.is_absolute (location)) {
				path = location;
			} else {
				path = Path.build_filename (launchers_dir (), location);
				if (!FileUtils.test (path, FileTest.EXISTS))
					path = null;
			}

			if (path != null)
				return new DesktopAppInfo.from_filename (path);

			var info = new DesktopAppInfo (location);
			if (info != null)
				path = info.get_filename ();
			return info;
		}

		private void describe (PanelObject item, GLib.Settings settings) {
			string? icon = null;

			item.type = settings.get_string ("object-type");
			switch (item.type) {
			case "applet":
				var iid = settings.get_string ("applet-iid");
				unowned AppletInfo? info = applets ().lookup (iid);

				if (info == null) {
					item.name = iid != "" ? iid : _("Applet");
					break;
				}
				item.name = info.name;
				if (info.icon != null && info.icon != "") {
					try {
						item.icon = GLib.Icon.new_for_string (info.icon);
					} catch (Error e) {
					}
				}
				break;
			case "launcher":
				string? path;
				var info = resolve_launcher (settings.get_string ("launcher-location"), out path);

				item.launcher = path;
				item.name = info != null ? info.get_name () : _("Launcher");
				item.icon = info != null ? info.get_icon () : null;
				break;
			case "menu":
				item.name = _("Main Menu");
				icon = "start-here";
				break;
			case "menu-bar":
				item.name = _("Menu Bar");
				icon = "start-here";
				break;
			case "separator":
				item.name = _("Separator");
				icon = "view-more-horizontal-symbolic";
				break;
			case "drawer":
				var tooltip = settings.get_string ("tooltip");

				item.name = tooltip != "" ? tooltip : _("Drawer");
				icon = "folder";
				break;
			case "action":
				switch (settings.get_string ("action-type")) {
				case "lock":           item.name = _("Lock Screen");       icon = "system-lock-screen"; break;
				case "logout":         item.name = _("Log Out");           icon = "system-log-out"; break;
				case "run":            item.name = _("Run Application");   icon = "system-run"; break;
				case "search":         item.name = _("Search for Files");  icon = "system-search"; break;
				case "force-quit":     item.name = _("Force Quit");        icon = "process-stop"; break;
				case "connect-server": item.name = _("Connect to Server"); icon = "network-server"; break;
				case "shutdown":       item.name = _("Shut Down");         icon = "system-shutdown"; break;
				default:               item.name = _("Action Button");     icon = "system-run"; break;
				}
				break;
			default:
				item.name = _("Unknown Item");
				break;
			}

			if (icon != null)
				item.icon = new ThemedIcon (icon);
			if (item.icon == null)
				item.icon = new ThemedIcon ("application-x-executable");
		}

		/* The items of a panel, in the order the panel shows them. */
		public GenericArray<PanelObject> objects (string toplevel_id) {
			var schema = lookup_schema (SCHEMA + ".object");
			bool pack = schema != null && schema.has_key ("pack-type") && schema.has_key ("pack-index");
			var result = new GenericArray<PanelObject> ();

			foreach (unowned string id in get_list ("object-id-list")) {
				var settings = object (id);

				if (settings.get_string ("toplevel-id") != toplevel_id)
					continue;

				var item = new PanelObject ();
				item.id = id;
				item.position = settings.get_int ("position");
				item.locked = settings.get_boolean ("locked");
				item.align = settings.get_boolean ("panel-right-stick") ? Align.END : Align.START;
				if (pack) {
					int pack_type = settings.get_enum ("pack-type");

					item.index = settings.get_int ("pack-index");
					if (pack_type != Align.START)
						item.align = (Align) pack_type;
				}
				describe (item, settings);
				result.add (item);
			}

			/* Without a running panel, approximate its order from the settings. */
			result.sort_with_data ((x, y) => {
				if (x.align != y.align)
					return (int) x.align - (int) y.align;
				if (x.index != y.index)
					return pack && x.align == Align.END ? y.index - x.index : x.index - y.index;
				if (x.position != y.position)
					return !pack && x.align == Align.END ? y.position - x.position : x.position - y.position;
				return strcmp (x.id, y.id);
			});

			/* A running panel knows the real order; the sort is stable for the rest. */
			try {
				var rank = new HashTable<string, int> (str_hash, str_equal);
				string[] order = Shell.get_objects (toplevel_id);

				for (int i = 0; i < order.length; i++)
					rank.insert (order[i], i + 1);
				result.sort_with_data ((x, y) => {
					uint rx = (uint) (rank.lookup (x.id) - 1);	/* unranked (0) wraps around to last */
					uint ry = (uint) (rank.lookup (y.id) - 1);
					return rx == ry ? 0 : rx < ry ? -1 : 1;
				});
			} catch (Error e) {
			}
			return result;
		}

		/* Returns whether the panel moved the item; throws only if nothing was moved. */
		public bool object_move (string toplevel_id, string object_id, int direction) throws Error {
			int start = index_of (Shell.get_objects (toplevel_id), object_id);
			bool moved = false;

			if (start < 0)
				return false;

			/* Crossing into another pack zone can take a move without changing the order. */
			for (int step = 0; step < 3; step++) {
				try {
					if (!Shell.move_object (object_id, direction))
						break;
				} catch (Error e) {
					if (!moved)
						throw e;
					break;
				}
				moved = true;

				try {
					if (index_of (Shell.get_objects (toplevel_id), object_id) != start)
						break;
				} catch (Error e) {
					break;
				}
			}
			return moved;
		}

		private int index_of (string[] ids, string id) {
			for (int i = 0; i < ids.length; i++) {
				if (ids[i] == id)
					return i;
			}
			return -1;
		}

		public void object_set_locked (string id, bool locked) {
			object (id).set_boolean ("locked", locked);
			GLib.Settings.sync ();
		}

		public void object_remove (string id, bool panel_running) {
			var attached = object (id).get_string ("attached-toplevel-id");

			remove_from_list ("object-id-list", id);
			if (attached != "")
				delete_toplevel (attached, !panel_running);
			if (!panel_running) {
				reset (object (id));
				GLib.Settings.sync ();
			}
		}

		/* System launchers are copied to the user's launcher folder before editing. */
		private string writable_launcher (PanelObject item) throws Error {
			var dir = launchers_dir ();

			if (item.launcher.has_prefix (dir) && FileUtils.test (item.launcher, FileTest.IS_REGULAR) &&
			    File.new_for_path (item.launcher).query_info (FileAttribute.ACCESS_CAN_WRITE, 0)
								 .get_attribute_boolean (FileAttribute.ACCESS_CAN_WRITE))
				return item.launcher;

			DirUtils.create_with_parents (dir, 0700);
			var base_name = Path.get_basename (item.launcher);
			var copy = Path.build_filename (dir, base_name);
			for (int n = 1; FileUtils.test (copy, FileTest.EXISTS); n++)
				copy = Path.build_filename (dir, "%d-%s".printf (n, base_name));

			File.new_for_path (item.launcher).copy (File.new_for_path (copy), FileCopyFlags.NONE);
			object (item.id).set_string ("launcher-location", copy);
			GLib.Settings.sync ();
			return copy;
		}

		public void edit_object (PanelObject item) throws Error {
			try {
				if (!Shell.show_properties (item.id))
					throw new IOError.NOT_SUPPORTED (_("This item has no properties to edit."));
				return;
			} catch (IOError.NOT_CONNECTED e) {
				/* The panel is not running: edit launchers directly. */
			}

			if (item.type != "launcher" || item.launcher == null)
				throw new IOError.NOT_SUPPORTED (_("This item can only be edited while the panel is running."));

			new Subprocess.newv ({ "mate-desktop-item-edit", writable_launcher (item) }, SubprocessFlags.NONE);
		}
	}
}
