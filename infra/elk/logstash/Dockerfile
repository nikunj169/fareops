# Config is baked in rather than bind-mounted, so the stack works with any Docker runtime
# (Colima only shares ~/fareops-data into its VM, not the repository).
FROM docker.elastic.co/logstash/logstash:8.19.26
RUN rm -f /usr/share/logstash/pipeline/logstash.conf
COPY config/logstash.yml /usr/share/logstash/config/logstash.yml
COPY pipeline/ /usr/share/logstash/pipeline/
