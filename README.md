National Sleep Research Resource
================================

[![Build Status](https://app.travis-ci.com/nsrr/sleepdata.org.svg?branch=main)](https://app.travis-ci.com/github/nsrr/sleepdata.org)
[![Code Climate](https://codeclimate.com/github/nsrr/sleepdata.org/badges/gpa.svg)](https://codeclimate.com/github/nsrr/sleepdata.org)

The application that runs https://sleepdata.org. Using Rails 6.1+ and Ruby 3.1+.

## Data Request Notice

The warning shown to every user on the page that precedes a data request
(`/data/requests/:dataset/start`) is markdown stored in
`config/data_request_notice.md`. Edit that file to change it for all datasets
(for example to add reminders about common reasons requests are sent back for
resubmission); it takes effect on the next deploy. If the file is empty or
missing, no notice is shown. Dataset specific text can still be added per
dataset with the dataset's "Request Warning" setting.

## Cached Dataset Statistics

The datasets index shows each dataset's file count, total file size, and
variable count. These are cached on the `datasets` table
(`current_files_count`, `current_files_size`, `current_variables_count`) instead
of being aggregated for every card on every page load. They are refreshed by
`Dataset#recompute_cached_stats!`, which runs after a file sync (the
`refresh`/folder index recompute API and the editor's reset index) and when the
default dictionary version changes (`update_default_version`). The migration
backfills existing datasets. To refresh a dataset manually:

```
RAILS_ENV=production rails runner 'Dataset.find_by_param("shhs").recompute_cached_stats!'
```

## Cached Download Totals

The admin stats page shows total files and bytes downloaded per dataset. Instead
of scanning the very large `dataset_file_audits` table on every load, the totals
are cached on the `datasets` table (`download_files_count`,
`download_files_size`) and kept current as audits are created and destroyed. The
migration backfills existing datasets. If the totals ever drift, recompute them
with `RAILS_ENV=production rails counters:reset` (this scans the audit table
once).

## Batched Lookups on List Pages

List and report pages should not run queries per row. The pages that do this
load what they need up front in a fixed number of queries and have tests that
check the query count does not grow with the number of rows:

- `preload_data_access` (`DatasetsHelper`): dataset cards on the datasets index.
- `preload_topic_reading` (`TopicsHelper`): the forum index.
- `Dataset.role_users_by_dataset`: reviewers, editors, and viewers for the admin
  Roles on Datasets page (four queries instead of three per dataset).
- `AdminController#agreement_reports`: status and tag counts for the Agreement
  Reports page come from grouped queries rather than one query per table cell.
- `Reply#rank` and `Reply.points`: replies loaded with the `points` scope use
  its precomputed `points` column instead of summing votes per reply (admin
  replies, blog replies).
- `preload_broadcast_replies_counts` (`BlogHelper`): reply counts and the
  preloaded authors and categories for the posts on the blog index.
- `preload_reply_tree` (`RepliesHelper`): nested replies on forum topics and blog
  posts load one level of replies per query (with authors, vote totals, the
  viewer's votes, read state, and editable state) instead of several queries per
  reply. Views then use `reply_children` and `first_reply_of_parent?`.
- `DataRequest#preload_coverage!`, `preload_dataset_slugs`, and
  `preload_data_request_details`: progress, datasets, specific purpose, and
  supporting documents for the data requests listed on `/data/requests`.
  `preload_coverage!` remembers responses and page coverage on the record, so
  only use it on records that are displayed and not modified afterwards (`reload`
  clears it).

## Dependency Notes

- Production runs Ruby 3.1. `selenium-webdriver` (system tests only) is only
  loaded on Ruby 3.2+, because the versions that allow rubyzip 3 require Ruby 3.2.
  Run system tests (`rails test:system`) on Ruby 3.2 or newer.
- `rubyzip` is 3.x. Use `Zip::File.open(path, create: true)` rather than the
  removed `Zip::File::CREATE` constant.
- `concurrent-ruby` 1.3.5+ no longer loads `logger`, which Rails 6.1 expects, so
  `config/boot.rb` requires it. Remove that line after upgrading Rails.
- `devise` 5 requires Rails 7.0 or newer, so Devise stays on 4.8 until Rails is
  upgraded.

## Setting up Daily Digest Emails

Edit Cron Jobs `sudo crontab -e` to run the task `lib/tasks/daily_digest.rake`

```
SHELL=/bin/bash
0 0 * * SUN source /etc/profile.d/rvm.sh && cd /var/www/sleepdata.org && rvm 3.1.2 && rails search:reset RAILS_ENV=production
0 1 * * 3 source /etc/profile.d/rvm.sh && cd /var/www/sleepdata.org && rvm 3.1.2 && rails weekly_reviewer_digest RAILS_ENV=production
0 1 * * * source /etc/profile.d/rvm.sh && cd /var/www/sleepdata.org && rvm 3.1.2 && rails reviewer_digest RAILS_ENV=production
0 2 * * * source /etc/profile.d/rvm.sh && cd /var/www/sleepdata.org && rvm 3.1.2 && rails search:index_dataset_pages RAILS_ENV=production
0 1 * * SUN source /etc/profile.d/rvm.sh && cd /var/www/sleepdata.org && rvm 3.1.2 && rails users:purge_unconfirmed_accounts RAILS_ENV=production
```

Refreshing Sitemap

```
SHELL=/bin/bash
0 1 * * * source /etc/profile.d/rvm.sh && cd /var/www/sleepdata.org && rvm 3.1.2 && rails sitemap:refresh RAILS_ENV=production
```

## Installing Mini Magick - Image Upload Resizing

In order to make full use of the `mini_magick` gem, the underlying ImageMagick
library and binaries needs to be compiled.

The following instructions are specific to CentOS and macOS systems.

### Installing JPEG and PNG libraries

In order for ImageMagick to be able to handle JPEGs, the jpeg development
libraries need to be installed first.

On CentOS:

```
sudo yum -y install libjpeg libjpeg-devel libpng libpng-devel
```

On macOS:

Download and install the prebuilt JPG and PNG DMG here:
http://ethan.tira-thompson.com/Mac_OS_X_Ports.html

Alternatively, you can compile them from source yourself. Libraries for macOS
libjpeg and libpng can be found here: http://www.libpng.org/pub/png/libpng.html,
http://www.ijg.org/files/


### Installing ImageMagick

Installing ImageMagick from source:
http://www.imagemagick.org/script/install-source.php

```
cd ~/code/source
curl http://www.imagemagick.org/download/ImageMagick.tar.gz | tar xvz
cd ImageMagick-*
./configure

  After .configure you should see a line that includes jpeg and png:
  DELEGATES       = mpeg jng jpeg png xml zlib

make
sudo make install
```

Make executables accessible by web server process using symbolic links:

```
sudo ln -s /usr/local/bin/convert /usr/bin/convert
sudo ln -s /usr/local/bin/identify /usr/bin/identify
sudo ln -s /usr/local/bin/mogrify /usr/bin/mogrify
```

### Verifying ImageMagick installation

Type the following to verify that the installation:

```
identify --version

  Version: ImageMagick 6.8.9-7 Q16 x86_64 2014-09-09 http://www.imagemagick.org
  Copyright: Copyright (C) 1999-2014 ImageMagick Studio LLC
  Features: DPC OpenMP
  Delegates: jng jpeg png xml zlib
```

To check that PNG and JPEG support were successfully enabled, run the following
command:

```
identify -list format
```

The list should include JPEG and PNG


## Installing PG

```
gem install pg -v=1.5.6 -- --with-pg-config=/usr/pgsql-9.5/bin/pg_config
```

## Testing

Update test database:

```
rails db:migrate RAILS_ENV=test
```

Run unit and integration tests:

```
rails test
```

Run system tests:

```
rails test:system
```

Run individual unit test:

```
rails test -n test_should_not_login_without_attestation
```

Run individual system test:

```
rails test test/system/folders_test.rb -n test_creating_a_folder
```

## License

The NSRR is released under the
[MIT License](http://www.opensource.org/licenses/MIT).
