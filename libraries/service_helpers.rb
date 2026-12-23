module TomcatCookbook
  module ServiceHelpers
    # the install path of this instance of tomcat
    # make sure it doesn't end in / as well as that causes issues in init scripts
    def derived_install_path
      new_resource.install_path ? new_resource.install_path.chomp('/') : "/opt/tomcat_#{new_resource.instance_name}"
    end

    # make sure catalina base is in the env_var has no matter what
    def envs_with_catalina_base
      entries = new_resource.env_vars
      entries = [entries] if entries.is_a?(Hash)
      vars = { 'CATALINA_BASE' => derived_install_path }
      entries.each { |entry| vars.merge!(entry.transform_keys(&:to_s)) }
      [vars]
    end
  end
end
