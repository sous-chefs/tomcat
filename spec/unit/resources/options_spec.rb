# frozen_string_literal: true

require 'spec_helper'

describe 'Tomcat instance management' do
  step_into :tomcat_install, :tomcat_service
  platform 'ubuntu', '24.04'

  context 'with explicit identity and webapps' do
    recipe do
      tomcat_install 'app' do
        tomcat_uid 2100
        tomcat_gid 2101
        exclude_root false
        tarball_path '/srv/tomcat builds/app.tar.gz'
      end
    end

    before do
      allow(File).to receive(:stat).and_call_original
      allow(File).to receive(:stat).with('/opt/tomcat_app_9_0_117//LICENSE').and_return(double(uid: 2100))
      allow(Etc).to receive(:getpwuid).and_call_original
      allow(Etc).to receive(:getpwuid).with(2100).and_return(double(name: 'tomcat_app'))
    end

    it { is_expected.to create_group('tomcat_app').with(gid: 2101) }
    it { is_expected.to create_user('tomcat_app').with(uid: 2100) }
    it 'quotes paths and allows ROOT without examples' do
      command = chef_run.execute('extract tomcat tarball').command
      expect(command).to include('tomcat\\ builds', 'webapps/examples')
      expect(command).not_to include('webapps/ROOT')
    end
  end

  context 'retiring a version' do
    recipe do
      tomcat_install 'retired' do
        preserve_archive true
        action :delete
      end
    end
    it { is_expected.not_to delete_file("#{Chef::Config['file_cache_path']}/apache-tomcat-9.0.117.tar.gz") }
    it 'rejects malformed versions' do
      expect { chef_run.find_resource(:tomcat_install, 'retired').version('9x0x117') }.to raise_error(Chef::Exceptions::ValidationFailed)
    end
  end

  context 'with explicit systemd policy' do
    recipe do
      tomcat_service 'app' do
        service_name 'web.service'
        env_vars [{ CATALINA_BASE: '/srv/app', OPT: 'one' }, { 'OPT' => 'two' }]
        restart_policy 'always'
        restart_delay 0
        limit_nofile 9000
        environment_file '/etc/default/app'
        start_timeout 90
      end
      tomcat_service 'worker' do
        env_vars JAVA_HOME: '/opt/jvm'
      end
    end

    it 'honours environment key precedence and unit settings' do
      service = chef_run.systemd_unit('web.service').content[:Service]
      expect(service).to include(Environment: ['CATALINA_BASE=/srv/app', 'OPT=two'], Restart: 'always',
                                 RestartSec: 0, LimitNOFILE: 9000, EnvironmentFile: '/etc/default/app', TimeoutStartSec: 90)
    end
    it 'accepts one hash and adds the default base' do
      expect(chef_run.systemd_unit('tomcat_worker.service').content[:Service][:Environment]).to eq(['CATALINA_BASE=/opt/tomcat_worker', 'JAVA_HOME=/opt/jvm'])
    end
  end
end
