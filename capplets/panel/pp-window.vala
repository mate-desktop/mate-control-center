/*
 * pp-window.vala: main window of the MATE panel properties tool
 *
 * Copyright (C) 2026 MATE Developers
 *
 * This program is free software; you can redistribute it and/or
 * modify it under the terms of the GNU General Public License as
 * published by the Free Software Foundation; either version 2 of the
 * License, or (at your option) any later version.
 */

[GtkTemplate (ui = "/org/mate/mcc/panel/pp-window.ui")]
public class PanelProperties.Window : Gtk.ApplicationWindow {

	private const int MIN_PANEL_SIZE = 12;
	private const int MAX_SIZE_RATIO = 5;
	private const uint SOON = 50;
	private const uint LATER = 300;

	private enum Column { LOCKED, LOCK_ICON, ICON, NAME, ID, EDITABLE }

	private const ActionEntry[] ACTIONS = {
		{ "add-panel", add_panel }, { "remove-panel", remove_panel }, { "reset", reset_panels },
		{ "help", open_help }, { "close", close_window },
		{ "add-item", add_item }, { "remove-item", remove_item }, { "edit-item", edit_item },
		{ "lock-item", lock_item }, { "move-up", move_up }, { "move-down", move_down }
	};

	[GtkChild] private unowned Gtk.InfoBar lockdown_bar;
	[GtkChild] private unowned Gtk.ComboBoxText panel_combo;
	[GtkChild] private unowned Gtk.Notebook notebook;
	[GtkChild] private unowned Gtk.Box general_content;
	[GtkChild] private unowned Gtk.ComboBoxText orientation_combo;
	[GtkChild] private unowned Gtk.ComboBoxText monitor_combo;
	[GtkChild] private unowned Gtk.SpinButton size_spin;
	[GtkChild] private unowned Gtk.Box background_content;
	[GtkChild] private unowned Gtk.RadioButton radio_none;
	[GtkChild] private unowned Gtk.RadioButton radio_color;
	[GtkChild] private unowned Gtk.RadioButton radio_image;
	[GtkChild] private unowned Gtk.RadioButton radio_tile;
	[GtkChild] private unowned Gtk.RadioButton radio_scale;
	[GtkChild] private unowned Gtk.RadioButton radio_stretch;
	[GtkChild] private unowned Gtk.ColorButton color_button;
	[GtkChild] private unowned Gtk.Scale opacity_scale;
	[GtkChild] private unowned Gtk.FileChooserButton image_chooser;
	[GtkChild] private unowned Gtk.Box applets_content;
	[GtkChild] private unowned Gtk.InfoBar not_running_bar;
	[GtkChild] private unowned Gtk.TreeSelection selection;
	[GtkChild] private unowned Gtk.ListStore store;
	[GtkChild] private unowned Gtk.Button button_lock;

	private GLib.Settings general = Config.general ();
	private GLib.Settings? toplevel = null;
	private GLib.Settings? background = null;
	private string? toplevel_id = null;
	private GenericArray<Monitor> monitors;
	private GenericArray<GLib.Settings> watchers = new GenericArray<GLib.Settings> ();
	private bool updating = false;
	private bool panel_running;
	private bool locked_down;
	private int panel_count = 0;
	private bool closed = false;
	private uint refresh_source = 0;
	private uint watch_id;
	private uint monitors_signal = 0;
	private DBusConnection? bus = null;

	static construct {
		/* The list store in the template has a GIcon column. */
		typeof (GLib.Icon).ensure ();
	}

	public Window (Gtk.Application application) {
		Object (application: application);
		add_action_entries (ACTIONS, this);

		var filter = new Gtk.FileFilter ();
		filter.set_filter_name (_("Images"));
		filter.add_pixbuf_formats ();
		image_chooser.add_filter (filter);

		general.changed["toplevel-id-list"].connect (on_panel_list_changed);
		general.changed["object-id-list"].connect (on_items_changed);
		general.changed["locked-down"].connect (apply_lockdown);

		panel_running = Shell.is_running ();
		watch_id = Bus.watch_name (BusType.SESSION, Shell.BUS_NAME, BusNameWatcherFlags.NONE,
					   () => set_panel_running (true), () => set_panel_running (false));
		try {
			bus = Bus.get_sync (BusType.SESSION);
			monitors_signal = bus.signal_subscribe (Shell.BUS_NAME, Shell.IFACE, "MonitorsChanged", Shell.PATH,
								null, DBusSignalFlags.NONE, () => schedule_refresh (SOON));
		} catch (Error e) {
		}
		monitors = Monitors.list (get_display ());
		get_display ().monitor_added.connect (on_display_changed);
		get_display ().monitor_removed.connect (on_display_changed);

		destroy.connect (() => {
			closed = true;
			if (refresh_source != 0)
				Source.remove (refresh_source);
			Bus.unwatch_name (watch_id);
			if (bus != null)
				bus.signal_unsubscribe (monitors_signal);
		});

		not_running_bar.visible = !panel_running;
		rebuild_combo (null);
		apply_lockdown ();
	}

	private void enable (string action, bool enabled) {
		((SimpleAction) lookup_action (action)).set_enabled (enabled);
	}

	private void show_error (string primary, string secondary) {
		var dialog = new Gtk.MessageDialog (this, Gtk.DialogFlags.MODAL | Gtk.DialogFlags.DESTROY_WITH_PARENT,
						    Gtk.MessageType.ERROR, Gtk.ButtonsType.CLOSE, "%s", primary);
		dialog.secondary_text = secondary;
		dialog.run ();
		dialog.destroy ();
	}

	private bool confirm (string primary, string secondary, string action) {
		var dialog = new Gtk.MessageDialog (this, Gtk.DialogFlags.MODAL | Gtk.DialogFlags.DESTROY_WITH_PARENT,
						    Gtk.MessageType.QUESTION, Gtk.ButtonsType.NONE, "%s", primary);
		dialog.secondary_text = secondary;
		dialog.add_buttons (_("_Cancel"), Gtk.ResponseType.CANCEL, action, Gtk.ResponseType.ACCEPT);
		dialog.set_default_response (Gtk.ResponseType.CANCEL);
		int response = dialog.run ();
		dialog.destroy ();
		return response == Gtk.ResponseType.ACCEPT;
	}

	/* Keeping up with the panel */

	private void set_panel_running (bool running) {
		panel_running = running;
		not_running_bar.visible = !running;
		schedule_refresh (running ? LATER : SOON);
	}

	private void schedule_refresh (uint delay) {
		if (closed)
			return;
		if (refresh_source != 0)
			Source.remove (refresh_source);

		refresh_source = Timeout.add (delay, () => {
			refresh_source = 0;
			var current = Monitors.list (get_display ());
			if (!Monitors.same (monitors, current)) {
				monitors = current;
				update_size_range ();
				fill_monitor_combo ();
				rebuild_combo (toplevel_id);
			}
			refresh_items ();
			return Source.REMOVE;
		});
	}

	private void on_display_changed () {
		schedule_refresh (LATER);
	}

	private void on_items_changed () {
		schedule_refresh (LATER);
	}

	private void on_item_changed () {
		schedule_refresh (150);
	}

	[GtkCallback]
	private void on_is_active_changed (Object window, ParamSpec pspec) {
		if (is_active)
			schedule_refresh (SOON);
	}

	private void apply_lockdown () {
		locked_down = general.get_boolean ("locked-down");
		lockdown_bar.visible = locked_down;
		general_content.sensitive = !locked_down;
		background_content.sensitive = !locked_down;
		enable ("add-panel", !locked_down);
		enable ("remove-panel", panel_count > 1 && !locked_down);
		enable ("reset", !locked_down);
		update_item_actions ();
	}

	/* Panel selector */

	private void rebuild_combo (string? select) {
		string[] ids = Config.toplevel_ids ();
		var seen = new HashTable<string, int> (str_hash, str_equal);

		updating = true;
		panel_combo.remove_all ();
		foreach (unowned string id in ids) {
			string label = Config.toplevel_label (id, monitors);
			int n = seen.lookup (label) + 1;

			seen.replace (label, n);
			panel_combo.append (id, n > 1 ? "%s (%d)".printf (label, n) : label);
		}
		if (select == null || !panel_combo.set_active_id (select))
			panel_combo.active = ids.length > 0 ? 0 : -1;
		updating = false;

		panel_count = ids.length;
		panel_combo.sensitive = panel_count > 0;
		enable ("remove-panel", panel_count > 1 && !locked_down);
		if (panel_combo.active_id != toplevel_id)
			show_panel (panel_combo.active_id);
	}

	[GtkCallback]
	private void on_panel_combo_changed (Gtk.ComboBox combo) {
		if (!updating && panel_combo.active_id != null && panel_combo.active_id != toplevel_id)
			show_panel (panel_combo.active_id);
	}

	private void on_panel_list_changed () {
		rebuild_combo (toplevel_id);
	}

	private void add_panel () {
		rebuild_combo (Config.toplevel_create (monitors));
	}

	private void remove_panel () {
		if (toplevel_id == null ||
		    !confirm (_("Delete this panel?"), _("When a panel is deleted, the panel and its settings are lost."), _("_Delete")))
			return;

		/* A copy: deleting re-selects another panel, which replaces toplevel_id. */
		string id = toplevel_id;
		if (!Config.toplevel_delete (id, panel_running))
			show_error (_("Cannot delete this panel"), _("You must always have at least one panel."));
		rebuild_combo (null);
	}

	private void reset_panels () {
		if (!confirm (_("Reset all panels?"),
			      _("All panels and their contents will be replaced by the default layout. This cannot be undone."),
			      _("_Reset")))
			return;

		Config.reset_all (panel_running);
		rebuild_combo (null);
	}

	private void open_help () {
		try {
			Gtk.show_uri_on_window (this, "help:mate-user-guide/gospanel-15", Gtk.get_current_event_time ());
		} catch (Error e) {
			show_error (_("Could not display help"), e.message);
		}
	}

	private void close_window () {
		destroy ();
	}

	/* The pages of one panel. Settings that map onto widgets directly are
	 * exposed as actions; the template attaches the widgets to them. */
	private void show_panel (string? id) {
		/* Unbind first: binding to the new panel would write its values to the old one. */
		GLib.Settings.unbind (orientation_combo, "active-id");
		GLib.Settings.unbind (size_spin, "value");
		toplevel_id = id;
		notebook.sensitive = general_content.visible = background_content.visible = applets_content.visible = id != null;
		if (id == null) {
			store.clear ();
			update_item_actions ();
			return;
		}

		toplevel = Config.toplevel (id);
		var toplevel_actions = new SimpleActionGroup ();
		foreach (unowned string key in new string[] { "expand", "auto-hide", "enable-buttons", "enable-arrows" })
			toplevel_actions.add_action (toplevel.create_action (key));
		insert_action_group ("toplevel", toplevel_actions);

		fill_monitor_combo ();
		update_size_range ();
		toplevel.bind ("orientation", orientation_combo, "active-id", SettingsBindFlags.NO_SENSITIVITY);
		toplevel.bind ("size", size_spin, "value", SettingsBindFlags.DEFAULT);
		update_orientation_sensitivity ();
		toplevel.changed.connect (on_toplevel_changed);

		/* Not the radios: in GTK 3 a radio group attached to an action
		 * re-activates the radio it turns off, and the two fight forever. */
		background = Config.background (id);
		var background_actions = new SimpleActionGroup ();
		background_actions.add_action (background.create_action ("rotate"));
		insert_action_group ("background", background_actions);
		sync_background ();
		background.changed.connect (on_background_changed);

		refresh_items ();
	}

	/* General page */

	private void on_toplevel_changed (GLib.Settings settings, string key) {
		if (settings != toplevel)
			return;
		if (key == "expand")
			update_orientation_sensitivity ();
		if (key == "monitor")
			fill_monitor_combo ();
		if (key == "orientation" || key == "monitor")
			update_size_range ();
		if (key == "orientation" || key == "monitor" || key == "name")
			rebuild_combo (toplevel_id);
	}

	/* The panel only lets expanded panels change their orientation freely. */
	private void update_orientation_sensitivity () {
		orientation_combo.sensitive = toplevel.get_boolean ("expand") && toplevel.is_writable ("orientation");
	}

	private void update_size_range () {
		if (toplevel == null || monitors.length == 0)
			return;

		int orientation = toplevel.get_enum ("orientation");
		unowned Monitor monitor = Monitors.lookup (monitors, toplevel.get_int ("monitor")) ?? monitors[0];
		int max = (orientation == ORIENT_TOP || orientation == ORIENT_BOTTOM
			   ? monitor.geometry.height : monitor.geometry.width) / MAX_SIZE_RATIO;

		size_spin.set_range (MIN_PANEL_SIZE, int.max (MIN_PANEL_SIZE, int.max (max, toplevel.get_int ("size"))));
	}

	private void fill_monitor_combo () {
		if (toplevel == null)
			return;

		int current = toplevel.get_int ("monitor");
		bool found = Monitors.lookup (monitors, current) != null;

		updating = true;
		monitor_combo.remove_all ();
		for (uint i = 0; i < monitors.length; i++)
			monitor_combo.append (monitors[i].index.to_string (), monitors[i].label ());
		if (!found)
			monitor_combo.append (current.to_string (), _("Monitor %d (not connected)").printf (current + 1));
		monitor_combo.active_id = current.to_string ();
		updating = false;

		monitor_combo.sensitive = (monitors.length > 1 || !found) && toplevel.is_writable ("monitor");
	}

	[GtkCallback]
	private void on_monitor_combo_changed (Gtk.ComboBox combo) {
		if (updating || toplevel == null || monitor_combo.active_id == null)
			return;

		unowned Monitor? monitor = Monitors.lookup (monitors, int.parse (monitor_combo.active_id));
		if (monitor != null && monitor.index != toplevel.get_int ("monitor"))
			monitor.assign (toplevel);
	}

	/* Background page */

	[GtkCallback]
	private void on_background_type_toggled (Gtk.ToggleButton button) {
		if (!updating && button.active)
			background.set_string ("type", button == radio_color ? "color" : button == radio_image ? "image" : "none");
	}

	[GtkCallback]
	private void on_background_style_toggled (Gtk.ToggleButton button) {
		if (updating || !button.active)
			return;

		/* Both keys at once: in between, fit+stretch would select another radio.
		 * A separate object, since delay-apply mode cannot be left again. */
		var settings = Config.background (toplevel_id);
		settings.delay ();
		settings.set_boolean ("fit", button == radio_scale);
		settings.set_boolean ("stretch", button == radio_stretch);
		settings.apply ();
	}

	private void on_background_changed (GLib.Settings settings, string key) {
		if (settings == background)
			sync_background ();
	}

	private void sync_background () {
		Gdk.RGBA color = {};
		var image = background.get_string ("image");

		updating = true;
		var type = background.get_string ("type");
		(type == "color" ? radio_color : type == "image" ? radio_image : radio_none).active = true;
		(background.get_boolean ("stretch") ? radio_stretch : background.get_boolean ("fit") ? radio_scale : radio_tile).active = true;

		if (!color.parse (background.get_string ("color")))
			color.parse ("rgb(0,0,0)");
		opacity_scale.set_value (color.alpha * 100.0);
		color.alpha = 1.0;
		color_button.rgba = color;

		if (image != "")
			image_chooser.set_filename (image);
		else
			image_chooser.unselect_all ();

		updating = false;
	}

	[GtkCallback]
	private void on_background_color_changed (Gtk.Widget widget) {
		if (updating || background == null)
			return;

		Gdk.RGBA color = color_button.rgba;
		double alpha = opacity_scale.get_value () / 100.0;
		color.alpha = alpha >= 0.98 ? 1.0 : alpha <= 0.02 ? 0.0 : alpha;
		background.set_string ("color", color.to_string ());
	}

	[GtkCallback]
	private void on_background_image_set (Gtk.FileChooserButton chooser) {
		if (updating || background == null)
			return;

		var filename = image_chooser.get_filename ();
		if (filename != null && filename != "")
			background.set_string ("image", filename);
		else
			background.reset ("image");
	}

	/* Applets page */

	private void refresh_items () {
		if (toplevel_id == null)
			return;

		string? selected = selected_id ();
		var items = Config.objects (toplevel_id);

		/* Follow changes to the listed items, such as a launcher being renamed. */
		watchers = new GenericArray<GLib.Settings> ();
		updating = true;
		store.clear ();
		for (uint i = 0; i < items.length; i++) {
			unowned PanelObject item = items[i];
			Gtk.TreeIter iter;

			var settings = Config.object (item.id);
			settings.changed.connect (on_item_changed);
			watchers.add (settings);

			store.insert_with_values (out iter, -1,
						  Column.LOCKED, item.locked,
						  Column.LOCK_ICON, item.locked ? "changes-prevent-symbolic" : null,
						  Column.ICON, item.icon,
						  Column.NAME, item.name,
						  Column.ID, item.id,
						  Column.EDITABLE, item.can_edit (panel_running));
			if (item.id == selected)
				selection.select_iter (iter);
		}
		updating = false;
		update_item_actions ();
	}

	private string? selected_id () {
		Gtk.TreeIter iter;
		string? id = null;

		if (selection.get_selected (null, out iter))
			store.get (iter, Column.ID, out id);
		return id;
	}

	private bool row_locked (Gtk.TreeIter iter) {
		bool locked;

		store.get (iter, Column.LOCKED, out locked);
		return locked;
	}

	[GtkCallback]
	private void on_selection_changed (Gtk.TreeSelection selection) {
		if (!updating)
			update_item_actions ();
	}

	private void update_item_actions () {
		Gtk.TreeIter iter;
		bool selected = selection.get_selected (null, out iter) && !locked_down;
		bool locked = false;
		bool editable = false;
		bool can_up = false;
		bool can_down = false;

		if (selected) {
			store.get (iter, Column.LOCKED, out locked, Column.EDITABLE, out editable);
			if (panel_running && !locked) {
				Gtk.TreeIter other = iter;
				can_up = store.iter_previous (ref other) && !row_locked (other);
				other = iter;
				can_down = store.iter_next (ref other) && !row_locked (other);
			}
		}

		enable ("add-item", panel_running && !locked_down);
		enable ("remove-item", selected && !locked);
		enable ("edit-item", selected && editable);
		enable ("lock-item", selected);
		enable ("move-up", can_up);
		enable ("move-down", can_down);

		button_lock.label = selected && locked ? _("Un_lock") : _("_Lock");
		button_lock.image = new Gtk.Image.from_icon_name (selected && locked ? "changes-allow" : "changes-prevent",
								   Gtk.IconSize.BUTTON);
	}

	[GtkCallback]
	private void on_row_activated (Gtk.TreeView tree, Gtk.TreePath path, Gtk.TreeViewColumn? column) {
		activate_action ("edit-item", null);
	}

	private void add_item () {
		try {
			Shell.add_to_panel (toplevel_id);
		} catch (Error e) {
			show_error (_("Could not open the Add to Panel dialog"), e.message);
		}
	}

	private void remove_item () {
		Config.object_remove (selected_id (), panel_running);
		refresh_items ();
	}

	private void edit_item () {
		var items = Config.objects (toplevel_id);
		var id = selected_id ();

		for (uint i = 0; i < items.length; i++) {
			if (items[i].id != id)
				continue;
			try {
				Config.edit_object (items[i]);
			} catch (Error e) {
				show_error (_("Could not edit this item"), e.message);
			}
			break;
		}
	}

	private void lock_item () {
		Gtk.TreeIter iter;
		string id;
		bool locked;

		selection.get_selected (null, out iter);
		store.get (iter, Column.ID, out id, Column.LOCKED, out locked);
		Config.object_set_locked (id, !locked);
		refresh_items ();
	}

	private void move_item (int direction) {
		try {
			Config.object_move (toplevel_id, selected_id (), direction);
		} catch (Error e) {
			show_error (_("Could not move this item"), e.message);
		}
		refresh_items ();
	}

	private void move_up () {
		move_item (-1);
	}

	private void move_down () {
		move_item (1);
	}
}
