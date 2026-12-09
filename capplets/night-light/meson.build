add_languages('vala', required: true, native: false)

desktop = 'mate-night-light-properties.desktop'

i18n.merge_file(
  type: 'desktop',
  input: desktop + '.in',
  output: desktop,
  po_dir: po_dir,
  install: true,
  install_dir: mcc_desktopdir
)

sources = files('mate-night-light-properties.vala')

sources += gnome.compile_resources(
  'mate-night-light-properties-resources',
  'org.mate.mcc.night-light.gresource.xml',
  c_name: 'night_light_properties'
)

executable(
  'mate-night-light-properties',
  sources : sources,
  include_directories: config_inc,
  dependencies : [
    gtk_dep,
    gio_dep,
    meson.get_compiler('vala').find_library('posix'),
    meson.get_compiler('c').find_library('m', required: false),
  ],
  c_args : [
    '-include', 'config.h',
    '-DMATELOCALEDIR="@0@"'.format(mcc_localedir),
  ],
  install : true,
  install_dir : get_option('bindir')
)
