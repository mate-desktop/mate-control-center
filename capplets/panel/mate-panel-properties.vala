/*
 * mate-panel-properties.vala: entry point of the panel properties capplet
 *
 * Copyright (C) 2026 MATE Developers
 *
 * This program is free software; you can redistribute it and/or
 * modify it under the terms of the GNU General Public License as
 * published by the Free Software Foundation; either version 2 of the
 * License, or (at your option) any later version.
 */

namespace PanelProperties {

	private void on_activate (Gtk.Application application) {
		unowned List<Gtk.Window> windows = application.get_windows ();

		if (windows != null) {
			windows.data.present ();
			return;
		}

		if (!Config.available ()) {
			var dialog = new Gtk.MessageDialog (null, 0, Gtk.MessageType.ERROR, Gtk.ButtonsType.CLOSE,
							    "%s", _("MATE Panel is not installed"));

			dialog.secondary_text = _("The panel settings schemas could not be found.");
			dialog.run ();
			dialog.destroy ();
			return;
		}

		new Window (application).present ();
	}

	public static int main (string[] args) {
		Capplet.init (null, ref args);

		Environment.set_application_name (_("Panel Properties"));
		Gtk.Window.set_default_icon_name ("mate-panel");

		var application = new Gtk.Application ("org.mate.PanelProperties", ApplicationFlags.FLAGS_NONE);
		application.activate.connect (() => on_activate (application));

		return application.run (args);
	}
}
