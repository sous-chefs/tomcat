require 'shellwords'

provides :tomcat_install
unified_mode true
default_action :install

include TomcatCookbook::InstallHelpers

property :instance_name, String, name_property: true
property :version, String, default: '9.0.117', regex: /\A\d+\.\d+\.\d+\z/
property :version_archive, String, default: lazy { tomcat_archive_name(version) }
property :install_path, String, default: lazy { default_tomcat_install_path(instance_name, version) }
property :tarball_base_uri, String, default: 'http://archive.apache.org/dist/tomcat/', desired_state: false
property :checksum_base_uri, String, default: 'http://archive.apache.org/dist/tomcat/', desired_state: false
property :verify_checksum, [true, false], default: true, desired_state: false
property :dir_mode, String, default: '0750'
property :exclude_docs, [true, false], default: true, desired_state: false
property :exclude_examples, [true, false], default: true, desired_state: false
property :exclude_root, [true, false], default: lazy { exclude_examples }
property :preserve_archive, [true, false], default: false
property :tomcat_uid, Integer
property :tomcat_gid, Integer
property :exclude_manager, [true, false], default: false, desired_state: false
property :exclude_hostmanager, [true, false], default: false, desired_state: false
property :tarball_uri, String, default: lazy { default_tomcat_archive_uri(tarball_base_uri, version, version_archive) }, desired_state: false
property :checksum_uri, String, default: lazy { default_tomcat_checksum_uri(checksum_base_uri, version, version_archive) }, desired_state: false
property :tarball_path, String, default: lazy { |r| "#{Chef::Config['file_cache_path']}/#{r.version_archive}" }, desired_state: false
property :tarball_validate_ssl, [true, false], default: true, desired_state: false
property :tomcat_user, String, default: lazy { |r| "tomcat_#{r.instance_name}" }
property :tomcat_group, String, default: lazy { |r| "tomcat_#{r.instance_name}" }
property :tomcat_user_shell, String, default: '/bin/false'
property :create_user, [true, false], default: true, desired_state: false
property :create_group, [true, false], default: true, desired_state: false
property :create_symlink, [true, false], default: true, desired_state: false
property :symlink_path, String, default: lazy { default_tomcat_symlink_path(instance_name) }, desired_state: false

action :install do
  # Support file:// uri moniker but short-circuit into a better pattern.
  new_resource.tarball_path = new_resource.tarball_uri.sub(%r{^file://}, '') if new_resource.tarball_uri.start_with?('file://')

  # some RHEL systems lack tar in their minimal install
  package %w(tar gzip)

  group new_resource.tomcat_group do
    action :create
    gid new_resource.tomcat_gid if new_resource.tomcat_gid
    append true
    only_if { new_resource.create_group }
  end

  user new_resource.tomcat_user do
    gid new_resource.tomcat_group
    uid new_resource.tomcat_uid if new_resource.tomcat_uid
    shell new_resource.tomcat_user_shell
    system true
    action :create
    only_if { new_resource.create_user }
  end

  directory 'tomcat install dir' do
    mode new_resource.dir_mode.to_s
    path new_resource.install_path
    recursive true
    owner new_resource.tomcat_user
    group new_resource.tomcat_group
  end

  remote_file "apache #{new_resource.version} tarball" do
    source new_resource.tarball_uri
    path new_resource.tarball_path
    verify { |file| validate_tomcat_checksum(file, new_resource.version, new_resource.checksum_uri, new_resource.tarball_validate_ssl) } if new_resource.verify_checksum
    # If a file already exists at the path specified, and we skip checksum verification, then we can assume that the file was laid down by the user.
    action :create_if_missing unless new_resource.verify_checksum
  end

  execute 'extract tomcat tarball' do
    command extraction_command
    action :run
    creates ::File.join(new_resource.install_path, 'LICENSE')
  end

  # make sure the instance's user owns the instance install dir
  execute "chown #{new_resource.install_path} as #{new_resource.tomcat_user}" do
    command ['chown', '-R', "#{new_resource.tomcat_user}:#{new_resource.tomcat_group}", new_resource.install_path]
    action :run
    not_if { Etc.getpwuid(::File.stat("#{new_resource.install_path}/LICENSE").uid).name == new_resource.tomcat_user }
  end

  # create a link that points to the latest version of the instance
  link new_resource.symlink_path.to_s do
    to new_resource.install_path
    only_if { new_resource.create_symlink }
  end
end

action :delete do
  link new_resource.symlink_path.to_s do
    action :delete
    only_if { new_resource.create_symlink }
  end

  directory new_resource.install_path do
    recursive true
    action :delete
  end

  file new_resource.tarball_path do
    not_if { new_resource.preserve_archive }
    action :delete
  end
end

action_class do
  # build the extraction command based on the passed properties
  def extraction_command
    cmd = "tar -xzf #{Shellwords.escape(new_resource.tarball_path)} -C #{Shellwords.escape(new_resource.install_path)} --strip-components=1"
    cmd << " --exclude='*webapps/examples*'" if new_resource.exclude_examples
    cmd << " --exclude='*webapps/ROOT*'" if new_resource.exclude_root
    cmd << " --exclude='*webapps/docs*'" if new_resource.exclude_docs
    cmd << " --exclude='*webapps/manager*'" if new_resource.exclude_manager
    cmd << " --exclude='*webapps/host-manager*'" if new_resource.exclude_hostmanager
    cmd
  end
end

# retain backwards compatibility with the old property name
alias_method :sha1_base_path, :checksum_base_uri

# Semantically, these are uris, not paths.
alias_method :tarball_base_path, :tarball_base_uri
alias_method :checksum_base_path, :checksum_base_uri
