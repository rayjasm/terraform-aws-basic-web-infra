# Random ID

resource "random_id" "sample" {
  byte_length = 4
}

# AMI

data "aws_ami" "amazon_linux_2" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["amzn2-ami-hvm-*-x86_64-gp2"]
  }
}

# デフォルトVPC

data "aws_vpc" "default" {
  default = true
}

# デフォルトサブネット

data "aws_subnets" "default" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }
}

# IAM

# EC2にアタッチするIAMロール
resource "aws_iam_role" "example_ec2_role" {
  name = "example-ec2-ssm-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

# SSM用のAWS管理ポリシー
resource "aws_iam_role_policy_attachment" "example_ec2_ssm_policy" {
  role       = aws_iam_role.example_ec2_role.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

# EC2用のインスタンスプロファイル
resource "aws_iam_instance_profile" "example_ec2_profile" {
  name = "example-ec2-instance-profile"
  role = aws_iam_role.example_ec2_role.name
}

# セキュリティグループ

# ALB用セキュリティグループ
resource "aws_security_group" "example_alb_sg" {
  name        = "example-alb-sg"
  description = "Security group for example ALB"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# EC2用セキュリティグループ
resource "aws_security_group" "example_ec2_sg" {
  name        = "example-ec2-sg"
  description = "Security group for example EC2"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    from_port       = 80
    to_port         = 80
    protocol        = "tcp"
    security_groups = [aws_security_group.example_alb_sg.id]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# Launch Template

resource "aws_launch_template" "example_ec2" {
  name_prefix   = "example-ec2-"
  image_id      = data.aws_ami.amazon_linux_2.id
  instance_type = "t3.micro"

  iam_instance_profile {
    name = aws_iam_instance_profile.example_ec2_profile.name
  }

  network_interfaces {
    associate_public_ip_address = true
    security_groups             = [aws_security_group.example_ec2_sg.id]
  }

  tag_specifications {
    resource_type = "instance"

    tags = {
      Name = "example-ec2"
    }
  }

  user_data = base64encode(<<EOF
#!/bin/bash
yum update -y
amazon-linux-extras install nginx1 -y
systemctl enable nginx
systemctl start nginx
EOF
  )
}

# ALB

resource "aws_lb" "example_alb" {
  name               = "example-alb"
  load_balancer_type = "application"
  security_groups    = [aws_security_group.example_alb_sg.id]
  subnets            = data.aws_subnets.default.ids

  access_logs {
    bucket  = aws_s3_bucket.example_alb_logs.id
    prefix  = "alb-access"
    enabled = true
  }
}

resource "aws_lb_target_group" "example_tg" {
  name     = "example-tg"
  port     = 80
  protocol = "HTTP"
  vpc_id   = data.aws_vpc.default.id

  health_check {
    path = "/"
  }
}

resource "aws_lb_listener" "example_listener" {
  load_balancer_arn = aws_lb.example_alb.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.example_tg.arn
  }
}

# ALBアクセスログ

resource "aws_s3_bucket" "example_alb_logs" {
  bucket = "example-alb-access-logs-${random_id.sample.hex}"
}

resource "aws_s3_bucket_ownership_controls" "example_alb_logs" {
  bucket = aws_s3_bucket.example_alb_logs.id

  rule {
    object_ownership = "BucketOwnerPreferred"
  }
}

resource "aws_s3_bucket_acl" "example_alb_logs" {
  depends_on = [aws_s3_bucket_ownership_controls.example_alb_logs]
  bucket = aws_s3_bucket.example_alb_logs.id
  acl    = "private"
}

data "aws_elb_service_account" "this" {}

resource "aws_s3_bucket_policy" "example_alb_logs" {
  bucket = aws_s3_bucket.example_alb_logs.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { AWS = data.aws_elb_service_account.this.arn }
      Action    = "s3:PutObject"
      Resource  = "${aws_s3_bucket.example_alb_logs.arn}/*"
    }]
  })
}

# Auto Scaling Group

resource "aws_autoscaling_group" "example_asg" {
  name                      = "example-asg"
  min_size                  = 1
  max_size                  = 3
  desired_capacity          = 1
  vpc_zone_identifier       = data.aws_subnets.default.ids
  health_check_type         = "EC2"
  health_check_grace_period = 30

  mixed_instances_policy {
    instances_distribution {
      on_demand_percentage_above_base_capacity = 0
      spot_allocation_strategy                 = "lowest-price"
      spot_instance_pools                      = 2
    }

    launch_template {
      launch_template_specification {
        launch_template_id = aws_launch_template.example_ec2.id
        version            = "$Latest"
      }

      override { instance_type = "t3.micro" }
      override { instance_type = "t3a.micro" }
      override { instance_type = "t2.micro" }
    }
  }

  target_group_arns = [aws_lb_target_group.example_tg.arn]

  tag {
    key                 = "Name"
    value               = "example-ec2"
    propagate_at_launch = true
  }
}
