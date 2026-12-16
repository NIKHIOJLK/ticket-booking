# PostgreSQL 16 on RDS: private subnets, encrypted, TLS enforced (the default for
# PostgreSQL 15+ on RDS), reachable only from the app server's security group.

resource "random_password" "db" {
  length  = 32
  special = false # the password also goes into a postgres:// URL
}

resource "aws_db_subnet_group" "main" {
  name       = var.project
  subnet_ids = aws_subnet.private[*].id
}

resource "aws_db_instance" "main" {
  identifier     = "${var.project}-db"
  engine         = "postgres"
  engine_version = "16"
  instance_class = var.db_instance_class

  allocated_storage = 20
  storage_type      = "gp3"
  storage_encrypted = true

  db_name  = "ticket_booking"
  username = "ticketapp"
  password = random_password.db.result

  db_subnet_group_name   = aws_db_subnet_group.main.name
  vpc_security_group_ids = [aws_security_group.db.id]
  publicly_accessible    = false
  multi_az               = false # one AZ keeps the bill small; see docs for the trade-off

  backup_retention_period    = 1
  auto_minor_version_upgrade = true
  apply_immediately          = true

  # A portfolio deployment: allow `terraform destroy` without a final snapshot.
  deletion_protection = false
  skip_final_snapshot = true
}
