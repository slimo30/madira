"""
URL configuration for madira project.

The `urlpatterns` list routes URLs to views. For more information please see:
    https://docs.djangoproject.com/en/4.2/topics/http/urls/
Examples:
Function views
    1. Add an import:  from my_app import views
    2. Add a URL to urlpatterns:  path('', views.home, name='home')
Class-based views
    1. Add an import:  from other_app.views import Home
    2. Add a URL to urlpatterns:  path('', Home.as_view(), name='home')
Including another URLconf
    1. Import the include() function: from django.urls import include, path
    2. Add a URL to urlpatterns:  path('blog/', include('blog.urls'))
"""

from django.contrib import admin
from django.urls import path, include
from django.contrib.staticfiles.views import serve as serve_static
from drf_spectacular.views import SpectacularAPIView, SpectacularRedocView

urlpatterns = [
    path('admin/', admin.site.urls),
    path('api/', include('api.urls')),  # this includes your app routes
    
    path('api/schema/', SpectacularAPIView.as_view(), name='schema-json'),
    path('api/docs/', SpectacularRedocView.as_view(url_name='schema-json'), name='redoc'),
]

# The admin CSS/JS. There is no separate web server on the customer's PC, so
# Django serves these files itself, also when DEBUG is off (insecure=True only
# means "slower than a real web server").
urlpatterns += [
    path('static/<path:path>', serve_static, {'insecure': True}),
]
 