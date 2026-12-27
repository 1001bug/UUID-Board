#!/bin/bash

#behind the NGinX
export MOJO_REVERSE_PROXY=1
#export DBI_TRACE=1

# Start morbo
#exec morbo -m production -w templates -w app.conf -l http://0.0.0.0:8080 -v app.pl
exec morbo -w public -w templates -w app.conf  -l http://0.0.0.0:8080 -v app.pl

