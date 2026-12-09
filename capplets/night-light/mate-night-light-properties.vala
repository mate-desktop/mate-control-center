/*
 * mate-night-light-properties.vala - MATE night light preferences
 *
 * Copyright (C) 2026 Kerem Soke
 * Copyright (C) 2026 MATE Developers
 *
 * Ported from mate-redshift (https://github.com/KeremSoke/mate-redshift)
 * to the night light of mate-settings-daemon's color plugin, which has the
 * settings and D-Bus interface of gnome-settings-daemon's night light:
 * org.mate.SettingsDaemon.plugins.color and org.mate.SettingsDaemon.Color.
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 2 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program; if not, write to the Free Software
 * Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301, USA.
 */

[CCode (cname = "GETTEXT_PACKAGE")]
extern const string GETTEXT_PACKAGE;

[CCode (cname = "MATELOCALEDIR")]
extern const string MATELOCALEDIR;

namespace NightLight {

const string SCHEMA = "org.mate.SettingsDaemon.plugins.color";
const string BUS_NAME = "org.mate.SettingsDaemon.Color";
const string OBJECT_PATH = "/org/mate/SettingsDaemon/Color";
const string INTERFACE = "org.mate.SettingsDaemon.Color";
const string HELP_URI = "help:mate-user-guide/goscustdesk";

/* Seconds a preview lasts after the last move of the slider. */
const uint PREVIEW_SECONDS = 5;
/* How often to look for other gamma tools and refresh "On until 07:56". */
const uint REFRESH_SECONDS = 3;

/* ---- other programs that set the gamma ramps ----
 *
 * Only one program can own them: on X11 a second one makes the screen
 * flicker between the two, on Wayland it locks the settings daemon out. */

struct Rival {
    string name;        /* as in /proc/PID/comm */
    string? autostart;  /* its autostart entry, to turn off as well */
    string? unit;       /* its systemd user unit */
}

const Rival[] RIVALS = {
    { "redshift", null, null },
    { "redshift-gtk", "redshift-gtk.desktop", "redshift-gtk.service" },
    { "gammastep", null, null },
    { "gammastep-indicator", "gammastep-indicator.desktop", "gammastep-indicator.service" },
    { "wlsunset", null, null },
    { "rojo", "rojo.desktop", null }
};

struct Running {
    int pid;
    Rival rival;
}

/* This user's running gamma tools. */
Running[] find_rivals () {
    Running[] found = {};
    var uid = Posix.getuid ();
    try {
        var dir = Dir.open ("/proc");
        string? entry;
        while ((entry = dir.read_name ()) != null) {
            int pid;
            if (!int.try_parse (entry, out pid))
                continue;
            Posix.Stat st;
            if (Posix.stat ("/proc/" + entry, out st) != 0 || st.st_uid != uid)
                continue;
            string comm, proc_stat;
            try {
                FileUtils.get_contents ("/proc/%d/comm".printf (pid), out comm);
                FileUtils.get_contents ("/proc/%d/stat".printf (pid), out proc_stat);
            } catch (FileError e) {
                continue;   /* gone already */
            }
            /* skip zombies */
            if (proc_stat.substring (proc_stat.last_index_of_char (')') + 2, 1) == "Z")
                continue;
            foreach (var r in RIVALS) {
                if (r.name == comm.strip ())
                    found += Running () { pid = pid, rival = r };
            }
        }
    } catch (FileError e) {
        warning ("Cannot list processes: %s", e.message);
    }
    return found;
}

/* Names for a message, leaving out the helpers the user didn't start. */
string rival_names (Running[] running) {
    string[] names = {};
    foreach (var r in running) {
        var name = r.rival.name;
        if ((name == "redshift" && has_rival (running, "redshift-gtk")) ||
            (name == "gammastep" && has_rival (running, "gammastep-indicator")) ||
            name in names)
            continue;
        names += name;
    }
    return string.joinv (", ", names);
}

bool has_rival (Running[] running, string name) {
    foreach (var r in running) {
        if (r.rival.name == name)
            return true;
    }
    return false;
}

/* Hide an autostart entry for this user; the autostart spec lets a
 * Hidden=true file in ~/.config/autostart override the system one. */
void disable_autostart (string desktop_id) throws Error {
    const string GROUP = "Desktop Entry";
    var path = Path.build_filename (Environment.get_user_config_dir (), "autostart", desktop_id);
    var kf = new KeyFile ();
    if (FileUtils.test (path, FileTest.IS_REGULAR))
        kf.load_from_file (path, KeyFileFlags.KEEP_COMMENTS | KeyFileFlags.KEEP_TRANSLATIONS);
    kf.set_boolean (GROUP, "Hidden", true);
    kf.set_boolean (GROUP, "X-GNOME-Autostart-enabled", false);
    kf.set_boolean (GROUP, "X-MATE-Autostart-enabled", false);
    DirUtils.create_with_parents (Path.get_dirname (path), 0755);
    kf.save_to_file (path);
}

/* Stop them, and keep them from coming back at the next login. */
void stop_rivals (Running[] running) throws Error {
    foreach (var r in running) {
        if (r.rival.autostart != null)
            disable_autostart (r.rival.autostart);
        if (r.rival.unit != null)
            Process.spawn_command_line_sync ("systemctl --user disable --now " + r.rival.unit);
        Posix.kill (r.pid, Posix.Signal.TERM);   /* they reset the ramps on the way out */
    }
}

/* ---- the dialog ---- */

class Dialog : Object {
    private Settings settings = new Settings (SCHEMA);
    private DBusProxy? proxy;
    private string? unavailable;   /* why the daemon can't change the screen */
    private Running[] rivals = {};
    private bool updating;

    private Gtk.Dialog dialog;
    private Gtk.InfoBar service_bar;
    private Gtk.Label service_label;
    private Gtk.InfoBar rival_bar;
    private Gtk.Label rival_label;
    private Gtk.CheckButton enable_check;
    private Gtk.Label status_label;
    private Gtk.Scale temperature_scale;
    private Gtk.Label temperature_value;
    private Gtk.CheckButton disable_check;
    private Gtk.Widget temperature_grid;
    private Gtk.Widget temperature_hbox;
    private Gtk.Widget schedule_frame;
    private Gtk.RadioButton automatic_radio;
    private Gtk.RadioButton manual_radio;
    private Gtk.Widget automatic_vbox;
    private Gtk.Label sun_label;
    private Gtk.Widget manual_grid;
    private Gtk.SpinButton from_hour;
    private Gtk.SpinButton from_minute;
    private Gtk.SpinButton to_hour;
    private Gtk.SpinButton to_minute;

    public Dialog () {
        var builder = new Gtk.Builder.from_resource ("/org/mate/mcc/night-light/night-light-properties.ui");
        dialog = (Gtk.Dialog) builder.get_object ("night_light_dialog");
        service_bar = (Gtk.InfoBar) builder.get_object ("service_bar");
        service_label = (Gtk.Label) builder.get_object ("service_label");
        rival_bar = (Gtk.InfoBar) builder.get_object ("rival_bar");
        rival_label = (Gtk.Label) builder.get_object ("rival_label");
        enable_check = (Gtk.CheckButton) builder.get_object ("enable_check");
        status_label = (Gtk.Label) builder.get_object ("status_label");
        temperature_scale = (Gtk.Scale) builder.get_object ("temperature_scale");
        temperature_value = (Gtk.Label) builder.get_object ("temperature_value");
        disable_check = (Gtk.CheckButton) builder.get_object ("disable_check");
        temperature_grid = (Gtk.Widget) builder.get_object ("temperature_grid");
        temperature_hbox = (Gtk.Widget) builder.get_object ("temperature_hbox");
        schedule_frame = (Gtk.Widget) builder.get_object ("schedule_frame");
        automatic_radio = (Gtk.RadioButton) builder.get_object ("automatic_radio");
        manual_radio = (Gtk.RadioButton) builder.get_object ("manual_radio");
        automatic_vbox = (Gtk.Widget) builder.get_object ("automatic_vbox");
        sun_label = (Gtk.Label) builder.get_object ("sun_label");
        manual_grid = (Gtk.Widget) builder.get_object ("manual_grid");
        from_hour = (Gtk.SpinButton) builder.get_object ("from_hour");
        from_minute = (Gtk.SpinButton) builder.get_object ("from_minute");
        to_hour = (Gtk.SpinButton) builder.get_object ("to_hour");
        to_minute = (Gtk.SpinButton) builder.get_object ("to_minute");

        settings.bind ("night-light-enabled", enable_check, "active", SettingsBindFlags.DEFAULT);
        settings.bind ("night-light-use-geoclue", builder.get_object ("geoclue_check"), "active",
                       SettingsBindFlags.DEFAULT);

        temperature_scale.add_mark (2700, Gtk.PositionType.BOTTOM, null);
        temperature_scale.value_changed.connect (on_temperature_changed);
        automatic_radio.toggled.connect (() => {
            if (!updating)
                settings.set_boolean ("night-light-schedule-automatic", automatic_radio.active);
        });
        connect_time ("night-light-schedule-from", from_hour, from_minute);
        connect_time ("night-light-schedule-to", to_hour, to_minute);
        disable_check.toggled.connect (() => {
            if (!updating)
                set_daemon_property ("DisabledUntilTomorrow", disable_check.active);
        });

        rival_bar.response.connect (() => {
            try {
                stop_rivals (rivals);
            } catch (Error e) {
                show_error (_("Could not stop the other programs"), e.message);
            }
            Timeout.add (500, () => {
                refresh ();
                return Source.REMOVE;
            });
        });

        dialog.response.connect ((response) => {
            if (response == Gtk.ResponseType.HELP) {
                try {
                    Gtk.show_uri_on_window (dialog, HELP_URI, Gtk.get_current_event_time ());
                } catch (Error e) {
                    show_error (_("There was an error displaying help"), e.message);
                }
                return;
            }
            Gtk.main_quit ();
        });

        settings.changed.connect (() => {
            load_settings ();
            update_status ();
        });
        Timeout.add_seconds (REFRESH_SECONDS, () => {
            refresh ();
            return Source.CONTINUE;
        });

        load_settings ();
        refresh ();
        connect_bus.begin ();
        dialog.show ();
    }

    /* ---- settings -> widgets ---- */

    private void load_settings () {
        updating = true;
        temperature_scale.set_value (settings.get_uint ("night-light-temperature"));
        temperature_value.label = _("%u K").printf (settings.get_uint ("night-light-temperature"));
        bool automatic = settings.get_boolean ("night-light-schedule-automatic");
        (automatic ? automatic_radio : manual_radio).active = true;
        set_time (from_hour, from_minute, settings.get_double ("night-light-schedule-from"));
        set_time (to_hour, to_minute, settings.get_double ("night-light-schedule-to"));
        updating = false;

        bool enabled = settings.get_boolean ("night-light-enabled");
        temperature_grid.sensitive = temperature_hbox.sensitive = schedule_frame.sensitive = enabled;
        automatic_vbox.sensitive = automatic;
        manual_grid.sensitive = !automatic;
    }

    private void on_temperature_changed () {
        uint temperature = (uint) (Math.round (temperature_scale.get_value () / 100) * 100);
        temperature_value.label = _("%u K").printf (temperature);
        if (updating)
            return;
        settings.set_uint ("night-light-temperature", temperature);
        /* show it on the screen while it is being adjusted, even by day */
        if (proxy != null && proxy.g_name_owner != null)
            proxy.call.begin ("NightLightPreview", new Variant ("(u)", PREVIEW_SECONDS),
                              DBusCallFlags.NONE, -1, null, (obj, res) => {
                try {
                    proxy.call.end (res);
                    unavailable = null;
                } catch (Error e) {
                    DBusError.strip_remote_error (e);
                    unavailable = e.message;
                }
                update_status ();
            });
    }

    /* Hour and minute spinners stored as fractional hours in `key`. */
    private void connect_time (string key, Gtk.SpinButton hour, Gtk.SpinButton minute) {
        foreach (var spin in new Gtk.SpinButton[] { hour, minute }) {
            spin.output.connect ((s) => {
                s.text = "%02d".printf ((int) s.adjustment.value);
                return true;
            });
            spin.value_changed.connect (() => {
                if (!updating)
                    settings.set_double (key, hour.value + minute.value / 60.0);
            });
        }
    }

    private static void set_time (Gtk.SpinButton hour, Gtk.SpinButton minute, double hours) {
        int total = (int) Math.round (hours * 60);
        hour.value = (total / 60) % 24;
        minute.value = total % 60;
    }

    /* ---- the settings daemon ---- */

    private async void connect_bus () {
        try {
            proxy = yield new DBusProxy.for_bus (BusType.SESSION, DBusProxyFlags.DO_NOT_AUTO_START, null,
                                                 BUS_NAME, OBJECT_PATH, INTERFACE);
            proxy.g_properties_changed.connect (update_status);
            proxy.notify["g-name-owner"].connect (() => {
                unavailable = null;
                update_status ();
            });
        } catch (Error e) {
            warning ("Cannot reach the settings daemon: %s", e.message);
        }
        update_status ();
    }

    private bool connected {
        get { return proxy != null && proxy.g_name_owner != null; }
    }

    private Variant? get_prop (string name) {
        return connected ? proxy.get_cached_property (name) : null;
    }

    private bool get_bool (string name) {
        var v = get_prop (name);
        return v != null && v.get_boolean ();
    }

    private double get_hours (string name) {
        var v = get_prop (name);
        return v != null ? v.get_double () : -1;
    }

    private void set_daemon_property (string name, bool value) {
        if (!connected)
            return;
        proxy.call.begin ("org.freedesktop.DBus.Properties.Set",
                          new Variant ("(ssv)", INTERFACE, name, new Variant.boolean (value)),
                          DBusCallFlags.NONE, -1, null, (obj, res) => {
            try {
                proxy.call.end (res);
            } catch (Error e) {
                warning ("Cannot set %s: %s", name, e.message);
            }
        });
    }

    /* ---- daemon -> widgets ---- */

    private static string format_hours (double hours) {
        int total = (int) Math.round (hours * 60);
        return "%02d:%02d".printf ((total / 60) % 24, total % 60);
    }

    /* What night light is doing, in a few words, like mate-redshift. */
    private string? describe_state () {
        if (!connected || !settings.get_boolean ("night-light-enabled"))
            return null;
        if (get_bool ("DisabledUntilTomorrow"))
            return _("Off until tomorrow");

        bool sun = settings.get_boolean ("night-light-schedule-automatic") &&
                   get_hours ("Sunrise") >= 0 && get_hours ("Sunset") >= 0;
        if (get_bool ("NightLightActive")) {
            var end = sun ? get_hours ("Sunrise") : settings.get_double ("night-light-schedule-to");
            return _("On until %s").printf (format_hours (end));
        }
        var start = sun ? get_hours ("Sunset") : settings.get_double ("night-light-schedule-from");
        return _("Turns on at %s").printf (format_hours (start));
    }

    private void update_status () {
        string? problem = null;
        if (!settings.get_boolean ("active"))
            problem = _("The color plugin of the MATE settings daemon is turned off, so night light can't work.");
        else if (!connected)
            problem = _("The MATE settings daemon is not running, or it has no night light.");
        else if (unavailable != null)
            problem = _("Night light can't change the screen colors in this session: %s").printf (unavailable);
        service_label.label = problem ?? "";
        service_bar.visible = problem != null;

        var state = describe_state ();
        status_label.label = state ?? "";
        status_label.visible = state != null;

        updating = true;
        disable_check.active = get_bool ("DisabledUntilTomorrow");
        updating = false;
        disable_check.sensitive = connected && settings.get_boolean ("night-light-enabled") &&
                                  (get_bool ("NightLightActive") || disable_check.active);

        if (!connected)
            sun_label.label = "";
        else if (get_hours ("Sunrise") >= 0 && get_hours ("Sunset") >= 0)
            sun_label.label = _("Sunset at %s, sunrise at %s").printf (format_hours (get_hours ("Sunset")),
                                                                       format_hours (get_hours ("Sunrise")));
        else
            sun_label.label = _("Location unknown; the manual schedule is used until it is found.");
        sun_label.visible = sun_label.label != "";
    }

    /* Status text like "On until 07:56" goes stale, and other gamma tools
     * can be started behind our back. */
    private void refresh () {
        rivals = find_rivals ();
        rival_label.label = rivals.length > 0
            ? _("%s is also running and will fight night light over the screen colors.").printf (rival_names (rivals))
            : "";
        rival_bar.visible = rivals.length > 0;
        update_status ();
    }

    private void show_error (string primary, string secondary) {
        var error = new Gtk.MessageDialog (dialog, Gtk.DialogFlags.MODAL, Gtk.MessageType.ERROR,
                                           Gtk.ButtonsType.CLOSE, "%s", primary);
        error.secondary_text = secondary;
        error.run ();
        error.destroy ();
    }
}

}

int main (string[] args) {
    Intl.setlocale (LocaleCategory.ALL, "");
    Intl.bindtextdomain (GETTEXT_PACKAGE, MATELOCALEDIR);
    Intl.bind_textdomain_codeset (GETTEXT_PACKAGE, "UTF-8");
    Intl.textdomain (GETTEXT_PACKAGE);
    Gtk.init (ref args);

    var source = SettingsSchemaSource.get_default ();
    if (source == null || source.lookup (NightLight.SCHEMA, true) == null) {
        var error = new Gtk.MessageDialog (null, 0, Gtk.MessageType.ERROR, Gtk.ButtonsType.CLOSE,
                                           "%s", _("Night light is not available"));
        error.secondary_text = _("It needs a MATE settings daemon with the color plugin.");
        error.title = _("Night Light Preferences");
        error.run ();
        return 1;
    }

    var dialog = new NightLight.Dialog ();
    Gtk.main ();
    return dialog != null ? 0 : 1;
}
